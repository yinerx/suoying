import AppKit
import Combine
import ServiceManagement
import SwitcherCore

/// 开机启动：基于 macOS 公开 API `SMAppService.mainApp`，以系统真实状态为准（不另存 UserDefaults，
/// 避免与「系统设置 › 通用 › 登录项与扩展」不同步）。
@MainActor
final class LaunchAtLogin: ObservableObject {
    static let shared = LaunchAtLogin()

    /// 状态变化通知（供菜单栏与主窗口保持同步）。
    static let didChange = Notification.Name("SuoyingLaunchAtLoginDidChange")

    private struct SystemService: LaunchAtLoginService {
        var status: LaunchAtLoginStatus {
            switch SMAppService.mainApp.status {
            case .enabled: return .enabled
            case .notRegistered: return .disabled
            case .requiresApproval: return .requiresApproval
            case .notFound: return .unavailable
            @unknown default: return .unavailable
            }
        }

        func register() throws {
            try SMAppService.mainApp.register()
        }

        func unregister() throws {
            try SMAppService.mainApp.unregister()
        }
    }

    private let service: LaunchAtLoginService
    private var activeObserver: NSObjectProtocol?

    @Published private(set) var status: LaunchAtLoginStatus
    @Published private(set) var lastError: String?

    init(service: LaunchAtLoginService = SystemService()) {
        self.service = service
        self.status = service.status
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    deinit {
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
    }

    var isEnabled: Bool { status.isEnabled }
    var needsApproval: Bool { status.needsApproval }

    /// 重新从系统读取当前登录项状态（从「系统设置」切回来或打开菜单时调用）。
    func refresh() {
        let current = service.status
        if current != status {
            status = current
            NotificationCenter.default.post(name: Self.didChange, object: nil)
        }
        if current.isEnabled || current == .disabled {
            lastError = nil
        }
    }

    /// 开启或关闭开机启动。返回本次结果，调用方（如菜单栏）可据此决定是否弹窗提示。
    @discardableResult
    func setEnabled(_ enabled: Bool) -> LaunchAtLoginOutcome {
        let previous = service.status
        let outcome = LaunchAtLoginCoordinator.setEnabled(enabled, using: service)
        switch outcome {
        case .updated(let newStatus):
            status = newStatus
            lastError = nil
            if enabled, previous == .requiresApproval, newStatus == .requiresApproval {
                openSystemSettings()
            }
        case .failed(let newStatus, let message):
            status = newStatus
            lastError = message
        }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
        return outcome
    }

    /// 打开「系统设置 › 通用 › 登录项与扩展」。
    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
