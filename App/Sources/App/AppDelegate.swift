import AppKit

/// 入口。菜单栏 App（Info.plist 里 LSUIElement = YES），没有 Dock 图标和主窗口。
@main
enum SuoyingMain {
    @MainActor private static let delegate = AppDelegate()

    @MainActor
    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = WindowStore()
    private lazy var switcher = SwitcherController(store: store)
    private let onboarding = OnboardingWindowController()
    private let updater = UpdateController()
    private var statusMenu: StatusMenuController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Preferences.registerDefaults()
        statusMenu = StatusMenuController(
            onShowPermissions: { [weak self] in self?.onboarding.show() },
            onSameAppHotkeyChanged: { [weak self] enabled in self?.switcher.setSameAppHotkey(enabled: enabled) },
            onCheckForUpdates: { [weak self] in self?.updater.checkManually() }
        )
        store.start()
        switcher.onMissingAccessibility = { [weak self] in self?.onboarding.show() }
        switcher.installHotkeys()
        statusMenu?.setHotkeysFailed(switcher.hotkeysFailed)
        showOnboardingIfNeeded()
        updater.startAutomaticChecks()
    }

    /// 缺权限，或者第一次启动，就弹引导。
    private func showOnboardingIfNeeded() {
        guard !PermissionCenter.allGranted || !Preferences.onboardingShown else { return }
        Preferences.onboardingShown = true
        onboarding.show()
    }
}
