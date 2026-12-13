import AppKit
import ApplicationServices
import CoreGraphics
import SwitcherCore

/// 一次枚举的原始结果：值类型的快照 + 身份到 AXUIElement 的映射（聚焦时要用）。
struct EnumerationResult {
    var apps: [AppDescriptor] = []
    var probes: [AXWindowProbe] = []
    var servers: [ServerWindow] = []
    var elements: [WindowIdentity: AXUIElement] = [:]
    var observedPIDs: [pid_t] = []
}

/// 枚举当前 Space 的窗口。全部公开 API：
/// - NSWorkspace / NSRunningApplication：应用信息；
/// - AX `kAXWindowsAttribute`：窗口（默认只返回当前 Space + 最小化的窗口）；
/// - `CGWindowListCopyWindowInfo`：CGWindowID、layer、是否在屏幕上、z-order。
enum WindowEnumerator {
    /// 必须在主线程调用：NSRunningApplication 的属性只在主 RunLoop 上更新。
    static func runningApps() -> [AppDescriptor] {
        NSWorkspace.shared.runningApplications.map(descriptor)
    }

    static func descriptor(_ app: NSRunningApplication) -> AppDescriptor {
        let policy: AppActivationPolicy
        switch app.activationPolicy {
        case .regular: policy = .regular
        case .accessory: policy = .accessory
        case .prohibited: policy = .prohibited
        @unknown default: policy = .prohibited
        }
        return AppDescriptor(
            pid: app.processIdentifier,
            name: app.localizedName ?? app.bundleIdentifier ?? "?",
            bundleID: app.bundleIdentifier,
            activationPolicy: policy,
            isHidden: app.isHidden
        )
    }

    /// 各屏幕上全屏窗口的帧，换算成 CG 全局坐标（原点在主屏左上）。必须在主线程调用。
    /// - 整块屏幕；
    /// - 刘海屏上全屏窗口默认让出摄像头那一条：扣掉顶部安全区；
    /// - 「全屏时也显示菜单栏」打开时全屏窗口让出菜单栏：扣掉菜单栏高度。
    ///   只在这个设置打开时才补，否则其他桌面上拉满可见区域的普通窗口会被误认成全屏。
    static func fullScreenFrames() -> [WinRect] {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return [] }
        let menuBarInFullScreen = UserDefaults.standard.bool(forKey: "AppleMenuBarVisibleInFullscreen")
        let frames = NSScreen.screens.flatMap { screen -> [WinRect] in
            let frame = screen.frame
            let full = WinRect(
                x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height
            )
            var insets = [screen.safeAreaInsets.top]
            if menuBarInFullScreen {
                insets += [frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness]
            }
            let tops = Set(insets.map { Double($0) }.filter { $0 > 0 }).sorted()
            return [full] + tops.map { top in
                WinRect(x: full.x, y: full.y + top, width: full.width, height: full.height - top)
            }
        }
        return frames
    }

    /// 后台线程调用。先取一次 CGWindowList，筛出所有 `.regular` 应用与带普通层窗口的 `.accessory` 应用，
    /// 再并发读 AX，单个 app 卡住最多拖 `AXClient.messagingTimeout`。
    static func enumerate(apps: [AppDescriptor], ownPID: pid_t) -> EnumerationResult {
        let servers = serverWindows()
        let targetPIDs = WindowEnumerationPolicy.targetPIDs(apps: apps, servers: servers, ownPID: ownPID)
        var perApp = [[(AXWindowProbe, AXUIElement)]](repeating: [], count: targetPIDs.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: targetPIDs.count) { index in
            let windows = axWindows(pid: targetPIDs[index])
            lock.lock()
            perApp[index] = windows
            lock.unlock()
        }
        return assemble(apps: apps, servers: servers, observedPIDs: targetPIDs, perApp: perApp.flatMap { $0 })
    }

    private static func assemble(
        apps: [AppDescriptor], servers: [ServerWindow], observedPIDs: [pid_t],
        perApp: [(AXWindowProbe, AXUIElement)]
    ) -> EnumerationResult {
        var result = EnumerationResult(apps: apps, servers: servers, observedPIDs: observedPIDs)
        for (probe, element) in perApp {
            result.probes.append(probe)
            result.elements[probe.identity] = element
        }
        return result
    }

    static func axWindows(pid: pid_t) -> [(AXWindowProbe, AXUIElement)] {
        let app = AXClient.application(pid)
        return AXClient.elements(app, kAXWindowsAttribute).map { window in
            AXUIElementSetMessagingTimeout(window, AXClient.messagingTimeout)
            return (AXClient.probe(of: window, pid: pid), window)
        }
    }

    /// 顺序即 z-order（前到后）。不需要屏幕录制权限，只是没权限时没有标题。
    static func serverWindows() -> [ServerWindow] {
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        return list.enumerated().compactMap { serverWindow(from: $1, zIndex: $0) }
    }

    static func serverWindow(from info: [String: Any], zIndex: Int) -> ServerWindow? {
        guard let number = info[kCGWindowNumber as String] as? UInt32,
              let pid = info[kCGWindowOwnerPID as String] as? Int32,
              let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { return nil }
        return ServerWindow(
            windowID: number,
            pid: pid,
            layer: info[kCGWindowLayer as String] as? Int ?? 0,
            bounds: WinRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: bounds.height),
            isOnScreen: info[kCGWindowIsOnscreen as String] as? Bool ?? false,
            alpha: info[kCGWindowAlpha as String] as? Double ?? 1,
            title: info[kCGWindowName as String] as? String,
            zIndex: zIndex
        )
    }
}
