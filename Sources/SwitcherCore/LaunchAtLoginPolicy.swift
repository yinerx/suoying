import Foundation

/// 开机启动的系统状态（映射到 `SMAppService.Status`）。
public enum LaunchAtLoginStatus: Equatable, Sendable {
    /// 未注册开机启动（`notRegistered`）。
    case disabled
    /// 已启用开机启动（`enabled`）。
    case enabled
    /// 已注册，但需要在「系统设置 › 通用 › 登录项与扩展」中允许（`requiresApproval`）。
    case requiresApproval
    /// 无法找到对应服务（`notFound`），例如非标准打包路径。
    case unavailable

    public var isEnabled: Bool { self == .enabled }
    public var needsApproval: Bool { self == .requiresApproval }
}

/// 抽象系统登录项服务，便于纯逻辑单元测试。
public protocol LaunchAtLoginService {
    var status: LaunchAtLoginStatus { get }
    func register() throws
    func unregister() throws
}

/// 切换开机启动后的结果。
public enum LaunchAtLoginOutcome: Equatable, Sendable {
    /// 操作已完成，附带最新的系统状态。
    case updated(LaunchAtLoginStatus)
    /// 系统调用失败且状态未进入目标态，附带最新系统状态与错误描述。
    case failed(status: LaunchAtLoginStatus, message: String)
}

/// 菜单栏点击「开机启动」项时的下一步动作。
public enum LaunchAtLoginMenuAction: Equatable, Sendable {
    case setEnabled(Bool)
    case openSystemSettings
}

/// 开机启动状态协调逻辑。
public enum LaunchAtLoginCoordinator {
    /// 菜单栏点击时的动作：已启用就关闭；待系统设置允许就直接跳转登录项设置；其余情况尝试开启。
    public static func menuAction(for status: LaunchAtLoginStatus) -> LaunchAtLoginMenuAction {
        switch status {
        case .enabled:
            return .setEnabled(false)
        case .requiresApproval:
            return .openSystemSettings
        case .disabled, .unavailable:
            return .setEnabled(true)
        }
    }

    /// 尝试启用或关闭开机启动，始终以调用后的系统真实状态为准。
    public static func setEnabled(_ enabled: Bool, using service: LaunchAtLoginService) -> LaunchAtLoginOutcome {
        if enabled {
            if service.status == .enabled {
                return .updated(.enabled)
            }
            do {
                try service.register()
                return .updated(service.status)
            } catch {
                let current = service.status
                // macOS 在用户曾于系统设置中关闭过登录项时，register() 可能抛错同时把状态置为 requiresApproval。
                // 此时按待允许态引导去系统设置，而不是弹一条难以理解的底层报错。
                if current == .enabled || current == .requiresApproval {
                    return .updated(current)
                }
                return .failed(status: current, message: error.localizedDescription)
            }
        } else {
            let current = service.status
            if current == .disabled || current == .unavailable {
                return .updated(current)
            }
            do {
                try service.unregister()
                return .updated(service.status)
            } catch {
                let after = service.status
                if after == .disabled {
                    return .updated(.disabled)
                }
                return .failed(status: after, message: error.localizedDescription)
            }
        }
    }
}
