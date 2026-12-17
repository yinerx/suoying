// 纯数据模型。只依赖 Foundation，不碰 AppKit / AX / CoreGraphics，
// 平台层负责把 AXUIElement 和 CGWindowList 的结果转换成这些类型。

/// 窗口在本 App 里的身份：进程号 + AX 元素的哈希（CFHash）。
/// 不用私有的 `_AXUIElementGetWindow`，所以没有可靠的 CGWindowID 作身份。
public struct WindowIdentity: Hashable, Sendable, CustomStringConvertible {
    /// 身份从哪来：AX 元素的 CFHash，或（AX 从没看到过的窗口）CGWindowID。
    /// 分开存，两种 token 无论取什么值都不会相撞。
    public enum Source: Hashable, Sendable {
        case ax
        case server
    }

    public let pid: Int32
    public let token: Int
    public let source: Source

    public init(pid: Int32, token: Int, source: Source = .ax) {
        self.pid = pid
        self.token = token
        self.source = source
    }

    public var description: String { "\(pid):\(source == .ax ? "" : "cg")\(token)" }
}

/// 与 CoreGraphics 无关的矩形。坐标系约定：原点在主屏左上（AX / CG 全局坐标）。
public struct WinRect: Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// 四条边偏差之和，用于把 AX 窗口和 CG 窗口按位置配对。
    public func edgeDistance(to other: WinRect) -> Double {
        abs(x - other.x) + abs(y - other.y)
            + abs(width - other.width) + abs(height - other.height)
    }
}

/// `CGWindowListCopyWindowInfo` 里一扇窗口的快照（公开 API，无需屏幕录制权限，
/// 只是没有权限时拿不到标题）。
public struct ServerWindow: Equatable, Sendable {
    public let windowID: UInt32
    public let pid: Int32
    public let layer: Int
    public let bounds: WinRect
    public let isOnScreen: Bool
    public let alpha: Double
    public let title: String?
    /// 在 CGWindowList 结果中的序号，0 = 最前。
    public let zIndex: Int

    public init(
        windowID: UInt32, pid: Int32, layer: Int, bounds: WinRect,
        isOnScreen: Bool, alpha: Double = 1, title: String? = nil, zIndex: Int
    ) {
        self.windowID = windowID
        self.pid = pid
        self.layer = layer
        self.bounds = bounds
        self.isOnScreen = isOnScreen
        self.alpha = alpha
        self.title = title
        self.zIndex = zIndex
    }
}

/// 通过 AX 读到的一扇窗口（只含值，不含 AXUIElement 本身）。
public struct AXWindowProbe: Equatable, Sendable {
    public let identity: WindowIdentity
    public let role: String?
    public let subrole: String?
    public let title: String?
    public let frame: WinRect?
    public let isMinimized: Bool

    public init(
        identity: WindowIdentity, role: String?, subrole: String?,
        title: String?, frame: WinRect?, isMinimized: Bool
    ) {
        self.identity = identity
        self.role = role
        self.subrole = subrole
        self.title = title
        self.frame = frame
        self.isMinimized = isMinimized
    }
}

/// 应用的激活策略（对应 `NSApplication.ActivationPolicy`）。
public enum AppActivationPolicy: Equatable, Sendable {
    /// 普通应用（Dock 有图标，如 Safari、Xcode）。
    case regular
    /// 附属应用（`LSUIElement` / 菜单栏应用，没有 Dock 图标，但可以打开普通窗口并接收焦点）。
    case accessory
    /// 纯后台进程（无法激活、没有交互窗口）。
    case prohibited
}

/// 所属应用的信息（来自 NSRunningApplication）。
public struct AppDescriptor: Equatable, Sendable {
    public let pid: Int32
    public let name: String
    public let bundleID: String?
    public let activationPolicy: AppActivationPolicy
    public let isHidden: Bool

    public var isRegular: Bool { activationPolicy == .regular }
    public var canHaveSwitchableWindows: Bool { activationPolicy != .prohibited }

    public init(
        pid: Int32, name: String, bundleID: String?,
        activationPolicy: AppActivationPolicy = .regular, isHidden: Bool
    ) {
        self.pid = pid
        self.name = name
        self.bundleID = bundleID
        self.activationPolicy = activationPolicy
        self.isHidden = isHidden
    }
}

/// 合并 AX + CG + 应用信息之后、过滤之前的窗口候选。
public struct WindowCandidate: Equatable, Sendable {
    public let probe: AXWindowProbe
    public let app: AppDescriptor
    /// 按位置匹配到的 CG 窗口；匹配不上时为 nil（例如没有屏幕录制权限且位置变了）。
    public let server: ServerWindow?

    public init(probe: AXWindowProbe, app: AppDescriptor, server: ServerWindow?) {
        self.probe = probe
        self.app = app
        self.server = server
    }

    public var identity: WindowIdentity { probe.identity }
    public var pid: Int32 { app.pid }
    public var isMinimized: Bool { probe.isMinimized }

    /// 面板上显示的标题：窗口无标题时退回应用名。
    public var displayTitle: String {
        [probe.title, server?.title].compactMap { $0 }.first { !$0.isEmpty } ?? app.name
    }

    /// 窗口自身的标题（放在次要位置显示）；无标题、纯空白或与应用名相同时返回 `nil`，避免重复应用名。
    public var secondaryTitle: String? {
        let appName = app.name.trimmingEdgeWhitespace()
        for raw in [probe.title, server?.title] {
            guard let raw else { continue }
            let trimmed = raw.trimmingEdgeWhitespace()
            if !trimmed.isEmpty {
                return trimmed == appName ? nil : trimmed
            }
        }
        return nil
    }
}

private extension String {
    func trimmingEdgeWhitespace() -> String {
        let start = drop(while: \.isWhitespace)
        var end = start.endIndex
        while end > start.startIndex {
            let prev = start.index(before: end)
            if !start[prev].isWhitespace { break }
            end = prev
        }
        return String(start[..<end])
    }
}
