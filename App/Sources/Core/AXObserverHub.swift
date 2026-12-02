import ApplicationServices
import Foundation

/// 每个 app 一个 AXObserver（方案 2.1「保持列表新鲜」）。
/// 回调都跑在 `thread` 上；收到通知后交给 `onEvent`。
final class AXObserverHub {
    enum Event {
        case focusedWindowChanged(pid: pid_t, window: AXUIElement)
        case windowsChanged(pid: pid_t)
    }

    static let windowNotifications = [
        kAXWindowCreatedNotification,
        kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification,
        kAXUIElementDestroyedNotification,
        kAXTitleChangedNotification
    ]

    private let thread: RunLoopThread
    private var observers: [pid_t: AXObserver] = [:]
    var onEvent: ((Event) -> Void)?

    init(thread: RunLoopThread) {
        self.thread = thread
    }

    /// 在 `thread` 上调用。
    func observe(pid: pid_t) {
        guard observers[pid] == nil, let observer = makeObserver(pid: pid) else { return }
        let app = AXClient.application(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let names = [kAXFocusedWindowChangedNotification] + Self.windowNotifications
        for name in names {
            AXObserverAddNotification(observer, app, name as CFString, refcon)
        }
        thread.addSource(AXObserverGetRunLoopSource(observer))
        observers[pid] = observer
    }

    /// 在 `thread` 上调用。
    func stopObserving(pid: pid_t) {
        guard let observer = observers.removeValue(forKey: pid) else { return }
        thread.removeSource(AXObserverGetRunLoopSource(observer))
    }

    /// 在 `thread` 上调用：只保留仍在运行的 app。
    func sync(alive pids: Set<pid_t>) {
        Set(observers.keys).subtracting(pids).forEach(stopObserving)
        pids.forEach(observe)
    }

    private func makeObserver(pid: pid_t) -> AXObserver? {
        var observer: AXObserver?
        let status = AXObserverCreate(pid, axObserverCallback, &observer)
        return status == .success ? observer : nil
    }

    fileprivate func handle(element: AXUIElement, notification: String) {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success else { return }
        if notification == kAXFocusedWindowChangedNotification {
            onEvent?(.focusedWindowChanged(pid: pid, window: element))
        } else {
            onEvent?(.windowsChanged(pid: pid))
        }
    }
}

private func axObserverCallback(
    _ observer: AXObserver, _ element: AXUIElement,
    _ notification: CFString, _ refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    let hub = Unmanaged<AXObserverHub>.fromOpaque(refcon).takeUnretainedValue()
    hub.handle(element: element, notification: notification as String)
}
