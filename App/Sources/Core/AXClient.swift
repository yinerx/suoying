import ApplicationServices
import SwitcherCore

/// 一层很薄的 AX 封装。只用公开的 ApplicationServices API。
/// 所有调用都是跨进程 IPC，可能阻塞，调用方必须在后台线程用。
enum AXClient {
    /// 单个 app 无响应时最多等多久（秒）。系统默认约 1 秒，太长。
    static let messagingTimeout: Float = 0.25

    static func application(_ pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        return element
    }

    static func copy(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return error == .success ? value : nil
    }

    static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        copy(element, attribute) as? String
    }

    static func bool(_ element: AXUIElement, _ attribute: String) -> Bool {
        (copy(element, attribute) as? Bool) ?? false
    }

    static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let value = copy(element, attribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    static func elements(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
        (copy(element, attribute) as? [AXUIElement]) ?? []
    }

    static func point(_ element: AXUIElement) -> CGPoint? {
        var point = CGPoint.zero
        guard let value = axValue(element, kAXPositionAttribute),
              AXValueGetValue(value, .cgPoint, &point) else { return nil }
        return point
    }

    static func size(_ element: AXUIElement) -> CGSize? {
        var size = CGSize.zero
        guard let value = axValue(element, kAXSizeAttribute),
              AXValueGetValue(value, .cgSize, &size) else { return nil }
        return size
    }

    private static func axValue(_ element: AXUIElement, _ attribute: String) -> AXValue? {
        guard let value = copy(element, attribute),
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        return (value as! AXValue)
    }

    /// AX 坐标：原点在主屏左上，和 CGWindowList 的 bounds 一致，可直接比较。
    static func frame(_ element: AXUIElement) -> WinRect? {
        guard let origin = point(element), let size = size(element) else { return nil }
        return WinRect(
            x: Double(origin.x), y: Double(origin.y),
            width: Double(size.width), height: Double(size.height)
        )
    }

    @discardableResult
    static func set(_ element: AXUIElement, _ attribute: String, _ value: Bool) -> Bool {
        let cfValue: CFBoolean = value ? kCFBooleanTrue : kCFBooleanFalse
        return AXUIElementSetAttributeValue(element, attribute as CFString, cfValue) == .success
    }

    @discardableResult
    static func perform(_ element: AXUIElement, _ action: String) -> Bool {
        AXUIElementPerformAction(element, action as CFString) == .success
    }

    /// 窗口身份：pid + CFHash。同一窗口每次取到的 AXUIElement 满足 CFEqual，哈希也一致。
    static func identity(of window: AXUIElement, pid: pid_t) -> WindowIdentity {
        WindowIdentity(pid: pid, token: Int(bitPattern: UInt(CFHash(window))))
    }

    static func probe(of window: AXUIElement, pid: pid_t) -> AXWindowProbe {
        AXWindowProbe(
            identity: identity(of: window, pid: pid),
            role: string(window, kAXRoleAttribute),
            subrole: string(window, kAXSubroleAttribute),
            title: string(window, kAXTitleAttribute),
            frame: frame(window),
            isMinimized: bool(window, kAXMinimizedAttribute)
        )
    }
}
