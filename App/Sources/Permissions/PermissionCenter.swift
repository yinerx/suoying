import AppKit
import ApplicationServices
import CoreGraphics

/// 辅助功能 + 屏幕录制权限的检测、请求和跳转。
enum PermissionCenter {
    enum Kind {
        case accessibility
        case screenRecording

        var settingsURL: URL {
            switch self {
            case .accessibility:
                return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
            case .screenRecording:
                return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
            }
        }
    }

    #if DEBUG
    /// 仅 Debug：离屏渲染页面时把权限当作已授权（SUOYING_SNAPSHOT_PERMISSIONS=granted），避免提示条混进布局检查图。
    private static let snapshotGranted = ProcessInfo.processInfo.environment["SUOYING_SNAPSHOT_PERMISSIONS"] == "granted"
    #else
    private static let snapshotGranted = false
    #endif

    static var hasAccessibility: Bool { snapshotGranted || AXIsProcessTrusted() }

    /// 注意：用户刚在系统设置里勾选后，这里在 App 重启前可能仍返回 false（方案坑 16）。
    static var hasScreenRecording: Bool { snapshotGranted || CGPreflightScreenCaptureAccess() }

    static var allGranted: Bool { hasAccessibility && hasScreenRecording }

    static func isGranted(_ kind: Kind) -> Bool {
        switch kind {
        case .accessibility: return hasAccessibility
        case .screenRecording: return hasScreenRecording
        }
    }

    /// 触发系统授权弹窗（只有第一次会弹，之后要去系统设置里手动勾选）。
    static func request(_ kind: Kind) {
        switch kind {
        case .accessibility:
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        case .screenRecording:
            _ = CGRequestScreenCaptureAccess()
        }
    }

    static func openSettings(_ kind: Kind) {
        NSWorkspace.shared.open(kind.settingsURL)
    }

    /// 重新启动自己：屏幕录制（有时也包括辅助功能）授权后要重启才生效。
    static func relaunch() {
        let path = Bundle.main.bundleURL.path
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.5; /usr/bin/open -n \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
    }
}
