import Foundation
import SwitcherCore

/// 偏好开关，存 UserDefaults。菜单栏菜单与主窗口读写同一份，改动后发 `Preferences.didChange`。
///
/// 旧版本存过的 `panelStyle`（液态玻璃 / 宣纸）已不再读取：宣纸风格移除后面板固定为液态玻璃，
/// 存着 "paper" 的旧偏好自然失效，不需要迁移，也不删除用户的旧键。
enum Preferences {
    private enum Key {
        static let includeMinimized = "includeMinimized"
        static let includeHiddenApps = "includeHiddenApps"
        static let sameAppHotkey = "sameAppHotkeyEnabled"
        static let onboardingShown = "onboardingShown"
        static let statsPaused = "statsPaused"
        static let statsExcludedBundles = "statsExcludedBundles"
        static let statsRetentionMonths = "statsRetentionMonths"
        static let statsPeriod = "statsPeriod"
        static let automaticallyCheckForUpdates = "automaticallyCheckForUpdates"
        static let lastUpdateCheck = "lastUpdateCheck"
        static let dismissedUpdateVersionCode = "dismissedUpdateVersionCode"
    }

    private static var defaults: UserDefaults { .standard }

    static func registerDefaults() {
        defaults.register(defaults: [
            Key.includeMinimized: true,
            Key.includeHiddenApps: true,
            Key.sameAppHotkey: true,
            Key.onboardingShown: false,
            Key.statsPaused: false,
            Key.statsRetentionMonths: 0,
            Key.statsPeriod: "week",
            Key.automaticallyCheckForUpdates: true
        ])
    }

    static var includeMinimized: Bool {
        get { defaults.bool(forKey: Key.includeMinimized) }
        set { defaults.set(newValue, forKey: Key.includeMinimized); changed() }
    }

    static var includeHiddenApps: Bool {
        get { defaults.bool(forKey: Key.includeHiddenApps) }
        set { defaults.set(newValue, forKey: Key.includeHiddenApps); changed() }
    }

    /// ⌘` 会接管系统原生的同应用切窗快捷键，所以给个开关让用户按需启用。
    static var sameAppHotkeyEnabled: Bool {
        get { defaults.bool(forKey: Key.sameAppHotkey) }
        set { defaults.set(newValue, forKey: Key.sameAppHotkey); changed() }
    }

    static var onboardingShown: Bool {
        get { defaults.bool(forKey: Key.onboardingShown) }
        set { defaults.set(newValue, forKey: Key.onboardingShown) }
    }

    /// 偏好变化通知：菜单、主窗口、切换统计记录器各自刷新。
    static let didChange = Notification.Name("SuoyingPreferencesDidChange")

    private static func changed() {
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    /// 暂停切换统计：只停记录，不影响切换本身。
    static var statsPaused: Bool {
        get { defaults.bool(forKey: Key.statsPaused) }
        set { defaults.set(newValue, forKey: Key.statsPaused); changed() }
    }

    /// 不记入统计的 App（既不记为目标也不记为来源）。
    static var statsExcludedBundles: [String] {
        get { defaults.stringArray(forKey: Key.statsExcludedBundles) ?? [] }
        set { defaults.set(newValue, forKey: Key.statsExcludedBundles); changed() }
    }

    /// 统计保留月数，0 = 永久。
    static var statsRetentionMonths: Int {
        get { defaults.integer(forKey: Key.statsRetentionMonths) }
        set { defaults.set(newValue, forKey: Key.statsRetentionMonths); changed() }
    }

    /// 切换统计页上次选的周期（day / week / month）。
    static var statsPeriod: StatsPeriod.Kind {
        get { StatsPeriod.Kind(rawValue: defaults.string(forKey: Key.statsPeriod) ?? "") ?? .week }
        set { defaults.set(newValue.rawValue, forKey: Key.statsPeriod) }
    }

    /// 是否定期自动检查更新（默认开）。
    static var automaticallyCheckForUpdates: Bool {
        get { defaults.bool(forKey: Key.automaticallyCheckForUpdates) }
        set { defaults.set(newValue, forKey: Key.automaticallyCheckForUpdates); changed() }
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
