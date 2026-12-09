import AppKit
import CoreGraphics
import SwitcherCore

/// 前台 App 与系统状态的变化，喂给 `DwellTracker`。
enum ForegroundEvent {
    /// 前台 App 变了（所有途径：⌘Tab、Dock、点击窗口、Spotlight、⌘H、关窗等）。
    case activated(AppRef?)
    /// 暂停计时：休眠、屏幕休眠（含锁屏后熄屏）、切换到别的用户。
    case hold(DwellTracker.Hold)
    /// 恢复计时。
    case release(DwellTracker.Hold)
}

/// 监听 `NSWorkspace` 的公开通知：前台 App 变化、系统休眠 / 唤醒、屏幕休眠 / 唤醒、用户会话切换。
/// 只取 bundle id 与显示名，不读窗口标题或内容。
@MainActor
final class ForegroundObserver {
    private var observers: [NSObjectProtocol] = []

    /// 系统事件与对应的计时动作。
    private static let systemEvents: [(Notification.Name, ForegroundEvent)] = [
        (NSWorkspace.willSleepNotification, .hold(.systemSleep)),
        (NSWorkspace.didWakeNotification, .release(.systemSleep)),
        (NSWorkspace.screensDidSleepNotification, .hold(.screensSleep)),
        (NSWorkspace.screensDidWakeNotification, .release(.screensSleep)),
        (NSWorkspace.sessionDidResignActiveNotification, .hold(.sessionInactive)),
        (NSWorkspace.sessionDidBecomeActiveNotification, .release(.sessionInactive)),
    ]

    init(handler: @escaping @MainActor (ForegroundEvent) -> Void) {
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { note in
            let app = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication).map(Self.ref)
            MainActor.assumeIsolated { handler(.activated(app)) }
        })
        for (name, event) in Self.systemEvents {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { handler(event) }
            })
        }
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        for observer in observers { center.removeObserver(observer) }
    }

    /// 当前的前台 App。
    static var frontmostApp: AppRef? {
        NSWorkspace.shared.frontmostApplication.map(ref)
    }

    /// 与切换统计用同一套身份：没有 bundle id 的进程用「pid.显示名」。
    nonisolated static func ref(_ app: NSRunningApplication) -> AppRef {
        AppRef(bundleID: app.bundleIdentifier ?? "pid.\(app.localizedName ?? "unknown")", name: app.localizedName ?? "")
    }

    /// 最后一次键盘、鼠标、触控板操作的时间（公开 API `CGEventSource.secondsSinceLastEventType`）。
    static func lastInput(now: Date) -> Date {
        // kCGAnyInputEventType = ~0：任意输入事件。
        guard let any = CGEventType(rawValue: ~0) else { return now }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
        return now.addingTimeInterval(-max(0, idle))
    }
}
