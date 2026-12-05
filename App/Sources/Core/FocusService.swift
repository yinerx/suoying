import AppKit
import ApplicationServices
import OSLog

/// 把指定窗口切到前台。只用公开 API（方案 2.5 的 MVP 做法）：
/// 取消最小化 → kAXMainAttribute → kAXRaiseAction → NSRunningApplication.activate，
/// 之后读 kAXFocusedWindowAttribute 验证，失败重试一次（坑清单 18）。
///
/// 已知局限：macOS 14+ 的 activate() 只是「建议」，偶发窗口提起了但键盘焦点没过去。
/// 可靠的做法需要私有 API（SLPS），按方案放到 V1，本 MVP 不用。
final class FocusService {
    private let thread: RunLoopThread
    private let log = Logger(subsystem: "io.github.yinerx.suoying", category: "focus")
    /// 只在 `thread` 上读写。同时来了多个聚焦请求时以最新的为准。
    private var generation = 0

    init(thread: RunLoopThread) {
        self.thread = thread
    }

    func focus(window: AXUIElement, pid: pid_t) {
        thread.perform { [self] in
            generation += 1
            attempt(window: window, pid: pid, generation: generation, retriesLeft: 1)
        }
    }

    /// 只激活应用。用于没有 AX 元素的全屏窗口：系统会切到它所在的 Space。
    /// 也走 `thread` 并递增 `generation`：作废前一次还在等待验证的聚焦，
    /// 而且排在它可能发出的重试激活之后，不会被抢回去。
    func activate(pid: pid_t) {
        thread.perform { [self] in
            generation += 1
            DispatchQueue.main.async { Self.activate(pid: pid) }
        }
    }

    private func attempt(window: AXUIElement, pid: pid_t, generation token: Int, retriesLeft: Int) {
        guard token == generation else { return }
        raise(window)
        DispatchQueue.main.async { Self.activate(pid: pid) }
        thread.perform { [self] in
            // 给目标 app 一点时间处理激活，再验证。
            Thread.sleep(forTimeInterval: 0.12)
            verify(window: window, pid: pid, generation: token, retriesLeft: retriesLeft)
        }
    }

    private func verify(window: AXUIElement, pid: pid_t, generation token: Int, retriesLeft: Int) {
        guard token == generation, !Self.isFocused(window, pid: pid) else { return }
        guard retriesLeft > 0 else {
            log.info("focus not confirmed for pid \(pid)")
            return
        }
        attempt(window: window, pid: pid, generation: token, retriesLeft: retriesLeft - 1)
    }

    private func raise(_ window: AXUIElement) {
        if AXClient.bool(window, kAXMinimizedAttribute) {
            AXClient.set(window, kAXMinimizedAttribute, false)
        }
        AXClient.set(window, kAXMainAttribute, true)
        AXClient.perform(window, kAXRaiseAction)
    }

    private static func isFocused(_ window: AXUIElement, pid: pid_t) -> Bool {
        let app = AXClient.application(pid)
        guard let focused = AXClient.element(app, kAXFocusedWindowAttribute) else { return false }
        return CFEqual(focused, window)
    }

    private static func activate(pid: pid_t) {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        if app.isHidden { app.unhide() }
        // 不带 .activateAllWindows：只要刚被 raise 的那扇窗口在最前。
        app.activate(options: [])
    }
}
