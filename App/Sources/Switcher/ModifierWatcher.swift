import AppKit
import CoreGraphics

/// 检测「松开 ⌘」的兜底监听。
///
/// 正常情况下 `HotkeyCenter` 的 `CGEventTap` 会第一时间收到 `flagsChanged`；
/// 但 Secure Input 切换或极少数系统丢事件时，`flagsChanged` 可能缺失（坑清单 14），
/// 所以会话期间仍保留两路兜底：
/// 1. NSEvent 全局 + 本地 flagsChanged 监听，反应快；
/// 2. 每 30ms 轮询一次系统合成后的硬件修饰键状态，防止面板卡住不关。
@MainActor
final class ModifierWatcher {
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var pollTimer: Timer?
    private var onRelease: (() -> Void)?

    /// 当前 ⌘ 是否按着（读系统合成后的修饰键状态，公开 API）。
    static var isCommandHeld: Bool {
        CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand)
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
        guard let onRelease, !Self.isCommandHeld else { return }
        stop()
        onRelease()
    }
}
