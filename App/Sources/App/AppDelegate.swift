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
    private static let accessibilityChangedNotification = Notification.Name("com.apple.accessibility.api")

    private let store = WindowStore()
    private lazy var switcher = SwitcherController(store: store)
    private let onboarding = OnboardingWindowController()
    private let updater = UpdateController()
    private var statusMenu: StatusMenuController?
    private var accessibilityObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Preferences.registerDefaults()
        statusMenu = StatusMenuController(
            onShowPermissions: { [weak self] in self?.onboarding.show() },
            onSameAppHotkeyChanged: { [weak self] enabled in self?.switcher.setSameAppHotkey(enabled: enabled) },
            onCheckForUpdates: { [weak self] in self?.updater.checkManually() },
            onMenuWillOpen: { [weak self] in self?.refreshHotkeys() }
        )
        store.start()
        onboarding.onAccessibilityChanged = { [weak self] _ in self?.refreshHotkeys() }
        observeAccessibilityChanges()
        refreshHotkeys()
        showOnboardingIfNeeded()
        updater.startAutomaticChecks()
        #if DEBUG
        UIDevBuilder.shared.start()
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let accessibilityObserver {
            DistributedNotificationCenter.default().removeObserver(accessibilityObserver)
            self.accessibilityObserver = nil
        }
    }

    /// 缺权限，或者第一次启动，就弹引导。
    private func showOnboardingIfNeeded() {
        guard !PermissionCenter.allGranted || !Preferences.onboardingShown else { return }
        Preferences.onboardingShown = true
        onboarding.show()
    }

    /// 在辅助功能权限到位后立即建立 `CGEventTap`（空闲时不轮询）。
    private func observeAccessibilityChanges() {
        accessibilityObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.accessibilityChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // 系统在发完通知后极短时间内刷新 TCC 缓存，稍等一拍再检测。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                MainActor.assumeIsolated { self?.refreshHotkeys() }
            }
        }
    }

    private func refreshHotkeys() {
        switcher.ensureHotkeysInstalled()
        statusMenu?.setHotkeysFailed(switcher.hotkeysFailed)
    }
}
