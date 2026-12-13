@testable import SwitcherCore

/// 测试用的构造器，默认值都是「一扇正常的、在当前 Space 的标准窗口」。
enum Fixture {
    static let ownPID: Int32 = 1
    static let defaultFrame = WinRect(x: 100, y: 100, width: 800, height: 600)

    static func app(
        pid: Int32 = 100, name: String = "Notes",
        activationPolicy: AppActivationPolicy = .regular, isHidden: Bool = false
    ) -> AppDescriptor {
        AppDescriptor(
            pid: pid, name: name, bundleID: "test.\(name)",
            activationPolicy: activationPolicy, isHidden: isHidden
        )
    }

    static func probe(
        pid: Int32 = 100, token: Int = 1, role: String? = "AXWindow",
        subrole: String? = "AXStandardWindow", title: String? = "Doc",
        frame: WinRect? = Fixture.defaultFrame, minimized: Bool = false
    ) -> AXWindowProbe {
        AXWindowProbe(
            identity: WindowIdentity(pid: pid, token: token), role: role, subrole: subrole,
            title: title, frame: frame, isMinimized: minimized
        )
    }

    static func server(
        id: UInt32 = 10, pid: Int32 = 100, layer: Int = 0, bounds: WinRect = Fixture.defaultFrame,
        onScreen: Bool = true, alpha: Double = 1, title: String? = nil, z: Int = 0
    ) -> ServerWindow {
        ServerWindow(
            windowID: id, pid: pid, layer: layer, bounds: bounds,
            isOnScreen: onScreen, alpha: alpha, title: title, zIndex: z
        )
    }

    static func candidate(
        probe: AXWindowProbe = Fixture.probe(), app: AppDescriptor? = nil,
        server: ServerWindow? = Fixture.server()
    ) -> WindowCandidate {
        WindowCandidate(probe: probe, app: app ?? Fixture.app(pid: probe.identity.pid), server: server)
    }

    static func options(
        includeMinimized: Bool = true, includeHidden: Bool = false, restrictTo: Int32? = nil,
        fullScreenFrames: [WinRect] = []
    ) -> FilterOptions {
        FilterOptions(
            ownPID: ownPID, includeMinimized: includeMinimized,
            includeHiddenApps: includeHidden, restrictToPID: restrictTo,
            fullScreenFrames: fullScreenFrames
        )
    }

    /// 1512 × 982 的屏幕，以及刘海屏全屏时让出摄像头区域（顶部 33pt）的帧。
    static let screen = WinRect(x: 0, y: 0, width: 1512, height: 982)
    static let belowNotch = WinRect(x: 0, y: 33, width: 1512, height: 949)
}
