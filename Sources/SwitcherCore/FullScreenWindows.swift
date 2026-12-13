/// 全屏窗口：macOS 把每扇全屏窗口放进它自己的 Space。
///
/// 切换器只列当前 Space 的窗口，但全屏 Space 在用户心里不算「别的桌面」——
/// 浏览器全屏放视频时切到别的应用，再按 ⌘Tab 理应还能切回去（系统 ⌘Tab 就可以）。
/// AX 拿不到其他 Space 的窗口，CG 却能（`.optionAll`），所以这里只靠 CG 认出它们：
/// 普通层、不在屏幕上、没被 AX 配对、尺寸正好铺满某块屏幕（全屏帧）。
public enum FullScreenWindows {
    /// 位置尺寸与全屏帧的容差，与 AX / CG 配对同一口径。
    public static let tolerance: Double = WindowMatcher.tolerance

    /// 窗口尺寸是否正好铺满某块屏幕（含刘海屏全屏时让出摄像头区域的帧）。
    public static func isFullScreenSized(_ bounds: WinRect, frames: [WinRect]) -> Bool {
        frames.contains { bounds.edgeDistance(to: $0) <= tolerance }
    }

    /// 其他 Space 上的全屏窗口，转成候选。
    ///
    /// - `matchedWindowIDs`：已被 AX 配对的 CG 窗口，它们走常规过滤，这里跳过；
    /// - `knownProbeIDs`：本次 AX 已枚举到的身份，记忆里的身份若在其中就不重复加；
    /// - `remembered`：CG 窗口号 → 它上次在当前 Space 时配对到的 AX 身份。
    ///   用回同一身份，MRU 排序和聚焦才能接上；没记过的窗口用合成身份。
    public static func candidates(
        servers: [ServerWindow],
        apps: [AppDescriptor],
        matchedWindowIDs: Set<UInt32>,
        knownProbeIDs: Set<WindowIdentity>,
        remembered: [UInt32: WindowIdentity],
        options: FilterOptions
    ) -> [WindowCandidate] {
        guard !options.fullScreenFrames.isEmpty else { return [] }
        let qualified = qualifiedWindows(
            servers: servers, apps: apps, matchedWindowIDs: matchedWindowIDs, remembered: remembered, options: options
        )
        var picker = IdentityPicker(remembered: remembered, titled: titledScreens(qualified), knownProbeIDs: knownProbeIDs)
        return qualified.compactMap { entry -> WindowCandidate? in
            let (server, app) = entry
            guard let identity = picker.identity(for: server) else { return nil }
            return WindowCandidate(probe: probe(for: server, identity: identity), app: app, server: server)
        }
    }

    /// 按 z 序（前面的在前）筛出没被 AX 配对、符合全屏条件的窗口。
    private static func qualifiedWindows(
        servers: [ServerWindow], apps: [AppDescriptor], matchedWindowIDs: Set<UInt32>,
        remembered: [UInt32: WindowIdentity], options: FilterOptions
    ) -> [(ServerWindow, AppDescriptor)] {
        let appsByPID = Dictionary(apps.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        return servers
            .sorted { $0.zIndex < $1.zIndex }
            .compactMap { server -> (ServerWindow, AppDescriptor)? in
                guard !matchedWindowIDs.contains(server.windowID),
                      let app = appsByPID[server.pid],
                      qualifies(server, app: app, isRemembered: remembered[server.windowID] != nil, options: options) else { return nil }
                return (server, app)
            }
    }

    /// 同一应用同一块屏幕上已有带标题的全屏窗口时，空标题的才当作占位窗口。
    /// 不能一概丢空标题：网页全屏视频之类的独立全屏窗口在 CG 里可能就没有标题。
    private static func titledScreens(_ qualified: [(ServerWindow, AppDescriptor)]) -> Set<ScreenKey> {
        Set(qualified.compactMap { entry -> ScreenKey? in
            (entry.0.title ?? "").isEmpty ? nil : ScreenKey(pid: entry.0.pid, bounds: entry.0.bounds)
        })
    }

    /// 给每扇窗口定身份并去重（按 z 序依次调用，前面的优先）。
    private struct IdentityPicker {
        let remembered: [UInt32: WindowIdentity]
        let titled: Set<ScreenKey>
        let knownProbeIDs: Set<WindowIdentity>
        var seenIdentities = Set<WindowIdentity>()
        var seenUnremembered = Set<HelperKey>()

        mutating func identity(for server: ServerWindow) -> WindowIdentity? {
            let identity: WindowIdentity
            if let known = remembered[server.windowID] {
                // AX 验证过的真窗口：只按身份去重，同名同尺寸的两扇也都列出。
                identity = known
            } else {
                guard let fresh = unrememberedIdentity(for: server) else { return nil }
                identity = fresh
            }
            guard !knownProbeIDs.contains(identity), seenIdentities.insert(identity).inserted else { return nil }
            return identity
        }

        /// 没记过的：空标题的占位窗口跳过；同一应用同名同尺寸的多扇（全屏辅助窗口之类）只留最前面那扇。
        private mutating func unrememberedIdentity(for server: ServerWindow) -> WindowIdentity? {
            let screen = ScreenKey(pid: server.pid, bounds: server.bounds)
            if server.title == "", titled.contains(screen) { return nil }
            guard seenUnremembered.insert(HelperKey(screen: screen, title: server.title)).inserted else { return nil }
            return .serverOnly(pid: server.pid, windowID: server.windowID)
        }
    }

    private struct ScreenKey: Hashable {
        let pid: Int32
        let bounds: WinRect
    }

    private struct HelperKey: Hashable {
        let screen: ScreenKey
        let title: String?
    }

    static func qualifies(
        _ server: ServerWindow, app: AppDescriptor, isRemembered: Bool = false, options: FilterOptions
    ) -> Bool {
        let appAllowed: Bool
        switch app.activationPolicy {
        case .regular: appAllowed = true
        case .accessory: appAllowed = isRemembered
        case .prohibited: appAllowed = false
        }
        guard server.pid != options.ownPID, appAllowed,
              options.restrictToPID.map({ $0 == server.pid }) ?? true,
              !app.isHidden || options.includeHiddenApps,
              server.layer == 0, server.alpha > 0, !server.isOnScreen,
              isFullScreenSized(server.bounds, frames: options.fullScreenFrames) else { return false }
        return true
    }

    static func probe(for server: ServerWindow, identity: WindowIdentity) -> AXWindowProbe {
        AXWindowProbe(
            identity: identity, role: "AXWindow", subrole: "AXStandardWindow",
            title: server.title, frame: server.bounds, isMinimized: false
        )
    }
}

extension WindowIdentity {
    /// 只有 CG 信息、从没被 AX 看到过的窗口的身份。
    public static func serverOnly(pid: Int32, windowID: UInt32) -> WindowIdentity {
        WindowIdentity(pid: pid, token: Int(windowID), source: .server)
    }
}

/// 记住每个 CG 窗口最近一次配对到的 AX 身份。
/// 窗口进了别的 Space 后 AX 看不到它，靠这份记忆把它和 MRU、AX 元素接上。
public struct WindowIdentityMemory: Equatable, Sendable {
    public private(set) var identities: [UInt32: WindowIdentity] = [:]

    public init() {}

    /// 保持一对一：位置配对偶尔会把同一 AX 身份先后配给不同的 CG 窗口，只认最新的那次。
    public mutating func record(_ matches: [WindowIdentity: ServerWindow]) {
        let fresh = Set(matches.keys)
        identities = identities.filter { !fresh.contains($0.value) }
        for (identity, server) in matches {
            identities[server.windowID] = identity
        }
    }

    /// 窗口关掉后清掉它。
    public mutating func retain(aliveWindowIDs: Set<UInt32>) {
        identities = identities.filter { aliveWindowIDs.contains($0.key) }
    }
}
