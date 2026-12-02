import Foundation

/// MVP 只有三个开关，放在菜单栏里，存 UserDefaults。
enum Preferences {
    private enum Key {
        static let includeMinimized = "includeMinimized"
        static let includeHiddenApps = "includeHiddenApps"
        static let sameAppHotkey = "sameAppHotkeyEnabled"
        static let onboardingShown = "onboardingShown"
    }

    private static var defaults: UserDefaults { .standard }

    static func registerDefaults() {
        defaults.register(defaults: [
            Key.includeMinimized: true,
            Key.includeHiddenApps: false,
            Key.sameAppHotkey: true,
            Key.onboardingShown: false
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

    /// ⌥` 在美式键盘上是输入重音符的死键，注册成热键后就打不出来了，所以给个开关。
    static var sameAppHotkeyEnabled: Bool {
        get { defaults.bool(forKey: Key.sameAppHotkey) }
        set { defaults.set(newValue, forKey: Key.sameAppHotkey) }
    }

    static var onboardingShown: Bool {
        get { defaults.bool(forKey: Key.onboardingShown) }
        set { defaults.set(newValue, forKey: Key.onboardingShown) }
    }
}
