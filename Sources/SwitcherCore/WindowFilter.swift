/// 过滤选项。MVP 只做当前 Space，所以没有「所有桌面」开关；
/// 例外是全屏窗口（各占一个 Space），见 `FullScreenWindows`。
public struct FilterOptions: Equatable, Sendable {
    public var ownPID: Int32
    public var includeMinimized: Bool
    public var includeHiddenApps: Bool
    /// 非 nil 时只保留这个进程的窗口（同应用切换 ⌘`）。
    public var restrictToPID: Int32?
    /// 各屏幕上全屏窗口的帧（CG 全局坐标）。为空时不认全屏窗口。
    public var fullScreenFrames: [WinRect]

    public init(
        ownPID: Int32, includeMinimized: Bool = true,
        includeHiddenApps: Bool = true, restrictToPID: Int32? = nil,
        fullScreenFrames: [WinRect] = []
    ) {
        self.ownPID = ownPID
        self.includeMinimized = includeMinimized
        self.includeHiddenApps = includeHiddenApps
        self.restrictToPID = restrictToPID
        self.fullScreenFrames = fullScreenFrames
    }
}

/// 窗口被排除的原因。单测按原因断言，日志也打印它，方便实机调规则。
public enum ExclusionReason: String, Equatable, Sendable {
    case ownApp
    case otherApp
    case prohibitedApp
    case notAWindow
    case unsupportedSubrole
    case noGeometry
    case tooSmall
    case ghost
    case nonZeroLayer
    case transparent
    case appHidden
    case minimized
    case otherSpace
}

public enum WindowFilter {
    public static let standardSubroles: Set<String> = ["AXStandardWindow", "AXDialog"]
    /// 任一边小于它就当作零尺寸 / 辅助窗口。
    public static let minimumSide: Double = 32
    /// 无标题且任一边小于它就当作幽灵窗口。
    public static let ghostSide: Double = 120

    typealias Rule = (WindowCandidate, FilterOptions) -> ExclusionReason?

    /// 按顺序检查，返回第一条命中的排除原因。顺序有意义：先排除最确定的情况。
    static var rules: [Rule] { [
        ownApp, otherApp, prohibitedApp, notAWindow, unsupportedSubrole,
        geometry, ghost, layer, transparent, hidden, minimized, otherSpace
    ] }

    public static func exclusionReason(
        for candidate: WindowCandidate, options: FilterOptions
    ) -> ExclusionReason? {
        for rule in rules {
            if let reason = rule(candidate, options) { return reason }
        }
        return nil
    }

    public static func apply(
        _ candidates: [WindowCandidate], options: FilterOptions
    ) -> [WindowCandidate] {
        candidates.filter { exclusionReason(for: $0, options: options) == nil }
    }

    // MARK: - 单条规则

    static func ownApp(_ c: WindowCandidate, _ o: FilterOptions) -> ExclusionReason? {
        c.pid == o.ownPID ? .ownApp : nil
    }

    static func otherApp(_ c: WindowCandidate, _ o: FilterOptions) -> ExclusionReason? {
        guard let only = o.restrictToPID else { return nil }
        return c.pid == only ? nil : .otherApp
    }

    static func prohibitedApp(_ c: WindowCandidate, _ o: FilterOptions) -> ExclusionReason? {
        c.app.canHaveSwitchableWindows ? nil : .prohibitedApp
    }

    static func notAWindow(_ c: WindowCandidate, _ o: FilterOptions) -> ExclusionReason? {
        c.probe.role == "AXWindow" ? nil : .notAWindow
    }

    static func unsupportedSubrole(_ c: WindowCandidate, _ o: FilterOptions) -> ExclusionReason? {
        guard let subrole = c.probe.subrole else { return .unsupportedSubrole }
        return standardSubroles.contains(subrole) ? nil : .unsupportedSubrole
    }

    static func geometry(_ c: WindowCandidate, _ o: FilterOptions) -> ExclusionReason? {
        guard let frame = c.probe.frame else { return .noGeometry }
        return min(frame.width, frame.height) < minimumSide ? .tooSmall : nil
    }

    static func ghost(_ c: WindowCandidate, _ o: FilterOptions) -> ExclusionReason? {
        guard let frame = c.probe.frame, (c.probe.title ?? "").isEmpty else { return nil }
        return min(frame.width, frame.height) < ghostSide ? .ghost : nil
    }

    static func layer(_ c: WindowCandidate, _ o: FilterOptions) -> ExclusionReason? {
        guard let server = c.server else { return nil }
        return server.layer == 0 ? nil : .nonZeroLayer
    }

    static func transparent(_ c: WindowCandidate, _ o: FilterOptions) -> ExclusionReason? {
        guard let server = c.server else { return nil }
        return server.alpha <= 0 ? .transparent : nil
    }

    static func hidden(_ c: WindowCandidate, _ o: FilterOptions) -> ExclusionReason? {
        c.app.isHidden && !o.includeHiddenApps ? .appHidden : nil
    }

    static func minimized(_ c: WindowCandidate, _ o: FilterOptions) -> ExclusionReason? {
        c.isMinimized && !o.includeMinimized ? .minimized : nil
    }

    /// 没最小化、应用没隐藏，但 CG 说它不在屏幕上 → 在别的 Space。
    /// 匹配不到 CG 窗口时无法判断，保留（AX 默认本来就只返回当前 Space 的窗口）。
    /// 铺满屏幕的全屏窗口例外：它独占一个 Space，仍然要能切回去。
    static func otherSpace(_ c: WindowCandidate, _ o: FilterOptions) -> ExclusionReason? {
        guard !c.isMinimized, !c.app.isHidden, let server = c.server, !server.isOnScreen else { return nil }
        return FullScreenWindows.isFullScreenSized(server.bounds, frames: o.fullScreenFrames) ? nil : .otherSpace
    }
}

/// 决定要对哪些进程发 AX 窗口枚举和订阅 AXObserver。
/// 系统中常驻大量 `.accessory` 菜单栏 / XPC 辅助进程，没有普通层窗口的不必做跨进程 AX IPC。
public enum WindowEnumerationPolicy {
    public static func targetPIDs(
        apps: [AppDescriptor], servers: [ServerWindow], ownPID: Int32
    ) -> [Int32] {
        let normalWindowPIDs = Set(servers.compactMap { server -> Int32? in
            guard server.layer == 0, server.alpha > 0,
                  min(server.bounds.width, server.bounds.height) >= WindowFilter.minimumSide else { return nil }
            return server.pid
        })
        return apps.compactMap { app in
            guard app.pid != ownPID else { return nil }
            switch app.activationPolicy {
            case .regular:
                return app.pid
            case .accessory:
                return normalWindowPIDs.contains(app.pid) ? app.pid : nil
            case .prohibited:
                return nil
            }
        }
    }
}
