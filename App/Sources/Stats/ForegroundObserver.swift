import AppKit
import CoreGraphics
import IOKit.pwr_mgt
import SwitcherCore

/// 前台 App 与系统状态的变化，喂给 `SwitchDetector`（切换次数）与 `DwellTracker`（停留时长）。
enum ForegroundEvent {
    /// 前台 App 变了（所有途径：⌘Tab、Dock、点击窗口、Spotlight、快捷键启动器、首次打开、⌘H、关窗等）。
    case activated(AppRef?, pid: pid_t?)
    /// 暂停计时：系统睡眠、显示器休眠、锁屏、切换到别的用户。
    case hold(DwellTracker.Hold)
    /// 恢复计时。
    case release(DwellTracker.Hold)
}

/// 监听公开通知：`NSWorkspace` 的前台 App 变化、系统睡眠 / 唤醒、显示器休眠 / 唤醒、用户会话切换，
/// 以及 `DistributedNotificationCenter` 的锁屏 / 解锁（`com.apple.screenIsLocked` / `com.apple.screenIsUnlocked`）。
/// 只取 bundle id 与显示名，不读窗口标题或内容。
/// 由 `StatsRecorder` 持有，与 App 同生命周期，不需要在 deinit 里移除观察者（避免在非隔离的 deinit 里访问主线程属性）。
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
            let running = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let app = running.map(Self.ref)
            let pid = running?.processIdentifier
            MainActor.assumeIsolated { handler(.activated(app, pid: pid)) }
        })
        for (name, event) in Self.systemEvents {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { handler(event) }
            })
        }
        let distributed = DistributedNotificationCenter.default()
        for (name, event) in Self.lockEvents {
            observers.append(distributed.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { handler(event) }
            })
        }
    }

    /// 锁屏与解锁。
    private static let lockEvents: [(Notification.Name, ForegroundEvent)] = [
        (Notification.Name("com.apple.screenIsLocked"), .hold(.screenLocked)),
        (Notification.Name("com.apple.screenIsUnlocked"), .release(.screenLocked)),
    ]

    /// 当前的前台 App。
    static var frontmostApp: AppRef? {
        NSWorkspace.shared.frontmostApplication.map(ref)
    }

    /// 与切换统计用同一套身份：没有 bundle id 的进程用「pid.显示名」。
    nonisolated static func ref(_ app: NSRunningApplication) -> AppRef {
        AppRef(bundleID: app.bundleIdentifier ?? "pid.\(app.localizedName ?? "unknown")", name: app.localizedName ?? "")
    }

    /// 前台 App 是否持有阻止显示器休眠的电源断言（例如正在播放视频）。公开 API `IOPMCopyAssertionsByProcess`。
    static func frontmostPreventsDisplaySleep() -> Bool {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return false }
        return DisplaySleepAssertions.preventsDisplaySleep(pid: pid, assertionsByPID: assertionsByPID())
    }

    private static func assertionsByPID() -> [Int32: [[String: Any]]] {
        var raw: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&raw) == kIOReturnSuccess, let dict = raw?.takeRetainedValue() as NSDictionary? else {
            return [:]
        }
        var result: [Int32: [[String: Any]]] = [:]
        for (key, value) in dict {
            guard let pid = (key as? NSNumber)?.int32Value, let list = value as? [[String: Any]] else { continue }
            result[pid] = list
        }
        return result
    }

    /// 最后一次键盘、鼠标、触控板操作的时间（公开 API `CGEventSource.secondsSinceLastEventType`）。
    static func lastInput(now: Date) -> Date {
        // kCGAnyInputEventType = ~0：任意输入事件。
        guard let anyInput = CGEventType(rawValue: ~0) else { return now }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        return now.addingTimeInterval(-max(0, idle))
    }
}
