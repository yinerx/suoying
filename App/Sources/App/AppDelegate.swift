import AppKit

/// 入口。菜单栏常驻 App（Info.plist 里 LSUIElement = YES）：平时没有 Dock 图标；
/// 打开主窗口时临时切到 `.regular`，关窗后切回 `.accessory`（见 MainWindowController）。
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
    private lazy var recorder = StatsRecorder()
    private lazy var switcher = SwitcherController(store: store, recorder: recorder)
    private let updater = UpdateController()
    private let mainContext = MainContext()
    private lazy var mainModel = MainModel(recorder: recorder)
    private lazy var mainWindow = MainWindowController(model: mainModel, context: mainContext)
    private var statusMenu: StatusMenuController?
    private var accessibilityObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Preferences.registerDefaults()
        _ = recorder
        // 同一个 App 内的窗口切换（不经梭影）：复用窗口列表已有的 AX 焦点窗口通知。
        store.onFocusSample = { [weak self] sample in MainActor.assumeIsolated { self?.recorder.windowFocused(sample) } }
        mainContext.checkForUpdates = { [weak self] in
            self?.updater.checkManually()
            self?.mainContext.lastUpdateCheck = Preferences.lastUpdateCheck
        }
        mainContext.sameAppHotkeyChanged = { [weak self] enabled in self?.switcher.setSameAppHotkey(enabled: enabled) }
        mainContext.permissionsChanged = { [weak self] in self?.refreshHotkeys() }
        statusMenu = StatusMenuController(
            onShowPermissions: { [weak self] in self?.mainWindow.show(page: .privacy) },
            onSameAppHotkeyChanged: { [weak self] enabled in self?.switcher.setSameAppHotkey(enabled: enabled) },
            onCheckForUpdates: { [weak self] in self?.updater.checkManually() },
            onMenuWillOpen: { [weak self] in self?.refreshHotkeys() },
            onOpenMainWindow: { [weak self] page in self?.mainWindow.show(page: page) },
            todayCount: { [weak self] in self?.recorder.todayCount ?? 0 }
        )
        NSApp.mainMenu = MainMenuBuilder.make(
            target: self, openWindow: #selector(openMainWindowFromMenu), openSettings: #selector(openSettingsFromMenu)
        )
        #if DEBUG
        if SnapshotHarness.directory != nil {
            SnapshotHarness.run(model: mainModel, context: mainContext)
            return
        }
        #endif
        store.start()
        observeAccessibilityChanges()
        refreshHotkeys()
        showPermissionsIfNeeded()
        updater.startAutomaticChecks()
    }

    func applicationWillTerminate(_ notification: Notification) {
        recorder.flushSynchronously()
        if let accessibilityObserver {
            DistributedNotificationCenter.default().removeObserver(accessibilityObserver)
            self.accessibilityObserver = nil
        }
    }

    /// 再次启动 App（Spotlight、Finder 双击）或点 Dock 图标：打开主窗口。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        mainWindow.show()
        return false
    }

    /// 关掉主窗口不退出：梭影是常驻的切换器。
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc private func openMainWindowFromMenu() { mainWindow.show(page: .stats) }
    @objc private func openSettingsFromMenu() { mainWindow.show(page: .behavior) }

    /// 缺权限，或者第一次启动：打开主窗口并定位到「权限」页（替代原来单独的引导窗）。
    private func showPermissionsIfNeeded() {
        guard !PermissionCenter.allGranted || !Preferences.onboardingShown else { return }
        Preferences.onboardingShown = true
        mainWindow.show(page: .privacy)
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
        mainContext.hotkeysFailed = switcher.hotkeysFailed
    }
}

/// 主窗口打开（`.regular`）时菜单栏左侧显示的应用菜单。
@MainActor
enum MainMenuBuilder {
    static func make(target: AnyObject, openWindow: Selector, openSettings: Selector) -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: L10n.appName)
        appMenu.addItem(withTitle: "关于梭影", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settings = appMenu.addItem(withTitle: "设置…", action: openSettings, keyEquivalent: ",")
        settings.target = target
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏梭影", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.menuQuit, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        let open = windowMenu.addItem(withTitle: "梭影", action: openWindow, keyEquivalent: "0")
        open.target = target
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.windowsMenu = windowMenu
        return main
    }
}
