import AppKit
import CoreGraphics

/// 检测「松开 ⌥」。Carbon 热键只有按下事件，没有修饰键松开事件，所以要另外监听。
///
/// 两路并用（坑清单 14：修饰键事件会丢）：
/// 1. NSEvent 全局 + 本地 flagsChanged 监听（只读，需要辅助功能权限），反应快；
/// 2. 会话期间每 30ms 轮询一次硬件修饰键状态，兜底丢事件的情况。
@MainActor
final class ModifierWatcher {
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var pollTimer: Timer?
    private var onRelease: (() -> Void)?

    /// 当前 ⌥ 是否按着（读系统合成后的修饰键状态，公开 API）。
    static var isOptionHeld: Bool {
        CGEventSource.flagsState(.combinedSessionState).contains(.maskAlternate)
    }

    func start(onRelease: @escaping () -> Void) {
        stop()
        self.onRelease = onRelease
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            // 本地监听本来就在主线程回调。
            MainActor.assumeIsolated { self?.check() }
            return event
        }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
    }

    func stop() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
        pollTimer?.invalidate()
        pollTimer = nil
        onRelease = nil
    }

    private func check() {
        guard let onRelease, !Self.isOptionHeld else { return }
        stop()
        onRelease()
    }
}
