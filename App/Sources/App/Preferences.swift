import Foundation
import SwitcherCore

/// MVP 只有几个开关，放在菜单栏里，存 UserDefaults。
enum Preferences {
    private enum Key {
        static let includeMinimized = "includeMinimized"
        static let includeHiddenApps = "includeHiddenApps"
        static let sameAppHotkey = "sameAppHotkeyEnabled"
        static let onboardingShown = "onboardingShown"
        static let panelStyle = "panelStyle"
        static let automaticallyCheckForUpdates = "automaticallyCheckForUpdates"
        static let lastUpdateCheck = "lastUpdateCheck"
        static let dismissedUpdateVersionCode = "dismissedUpdateVersionCode"
        static let uiEngine = "uiEngine"
        static let rejectedUIBuild = "rejectedUIBuild"
    }

    private static var defaults: UserDefaults { .standard }

    static func registerDefaults() {
        defaults.register(defaults: [
            Key.includeMinimized: true,
            Key.includeHiddenApps: true,
            Key.sameAppHotkey: true,
            Key.onboardingShown: false,
            Key.panelStyle: PanelStyle.defaultStyle.rawValue,
            Key.uiEngine: UIEngine.defaultEngine.rawValue,
            Key.automaticallyCheckForUpdates: true
        ])
    }

    static var includeMinimized: Bool {
        get { defaults.bool(forKey: Key.includeMinimized) }
        set { defaults.set(newValue, forKey: Key.includeMinimized) }
    }

    static var includeHiddenApps: Bool {
        get { defaults.bool(forKey: Key.includeHiddenApps) }
        set { defaults.set(newValue, forKey: Key.includeHiddenApps) }
    }

    /// ⌘` 会接管系统原生的同应用切窗快捷键，所以给个开关让用户按需启用。
    static var sameAppHotkeyEnabled: Bool {
        get { defaults.bool(forKey: Key.sameAppHotkey) }
        set { defaults.set(newValue, forKey: Key.sameAppHotkey) }
    }

    static var onboardingShown: Bool {
        get { defaults.bool(forKey: Key.onboardingShown) }
        set { defaults.set(newValue, forKey: Key.onboardingShown) }
    }

    /// 切换面板风格：液态玻璃 / 宣纸。
    static var panelStyle: PanelStyle {
        get { PanelStyle(storedValue: defaults.string(forKey: Key.panelStyle)) }
        set { defaults.set(newValue.rawValue, forKey: Key.panelStyle) }
    }

    /// 切换面板的界面实现：SwiftUI / nsh（实验）。面板在第一次呼出时创建，改动重启后生效。
    static var uiEngine: UIEngine {
        get { UIEngine(storedValue: defaults.string(forKey: Key.uiEngine)) }
        set { defaults.set(newValue.rawValue, forKey: Key.uiEngine) }
    }

    /// 装上后没能正常画出来、被回滚的界面包 build：自动更新不再装它。
    static var rejectedUIBuild: Int? {
        get { defaults.object(forKey: Key.rejectedUIBuild) as? Int }
        set {
            if let newValue {
                defaults.set(newValue, forKey: Key.rejectedUIBuild)
            } else {
                defaults.removeObject(forKey: Key.rejectedUIBuild)
            }
        }
    }

    /// 是否定期自动检查更新（默认开）。
    static var automaticallyCheckForUpdates: Bool {
        get { defaults.bool(forKey: Key.automaticallyCheckForUpdates) }
        set { defaults.set(newValue, forKey: Key.automaticallyCheckForUpdates) }
    }

    /// 上次成功检查更新的时间。
    static var lastUpdateCheck: Date? {
        get { defaults.object(forKey: Key.lastUpdateCheck) as? Date }
        set {
            if let newValue {
                defaults.set(newValue, forKey: Key.lastUpdateCheck)
            } else {
                defaults.removeObject(forKey: Key.lastUpdateCheck)
            }
        }
    }

    /// 自动检查已经提示过的最大 versionCode（避免同一新版反复弹窗）。
    static var dismissedUpdateVersionCode: Int? {
        get { defaults.object(forKey: Key.dismissedUpdateVersionCode) as? Int }
        set {
            if let newValue {
                defaults.set(newValue, forKey: Key.dismissedUpdateVersionCode)
            } else {
                defaults.removeObject(forKey: Key.dismissedUpdateVersionCode)
            }
        }
    }
}
