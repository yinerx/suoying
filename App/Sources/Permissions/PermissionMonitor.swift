import Combine
import Foundation

/// 权限引导窗用的权限状态轮询。
///
/// 只在引导窗可见时每秒轮询一次：`OnboardingWindowController` 在 `show()` 时 `start()`，
/// 窗口关闭（`windowWillClose`）时 `stop()`。窗口 `isReleasedWhenClosed = false` 会被复用，
/// 所以不能把计时器挂在视图上随视图常驻，否则关窗后仍在后台空转。
@MainActor
final class PermissionMonitor: ObservableObject {
    @Published private(set) var accessibility = PermissionCenter.hasAccessibility
    @Published private(set) var screenRecording = PermissionCenter.hasScreenRecording

    private var timer: Timer?
    var onAccessibilityChanged: ((Bool) -> Void)?

    var allGranted: Bool { accessibility && screenRecording }
    var isPolling: Bool { timer != nil }

    /// 立即读一次，再开始每秒轮询。重复调用不会叠加计时器。
    func start() {
        refresh()
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        let ax = PermissionCenter.hasAccessibility
        let screen = PermissionCenter.hasScreenRecording
        if accessibility != ax {
            accessibility = ax
            onAccessibilityChanged?(ax)
        }
        if screenRecording != screen { screenRecording = screen }
    }
}
