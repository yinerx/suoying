import AppKit
import SwitcherCore

/// 菜单栏图标与菜单。完整设置与切换统计在主窗口里，菜单保留常用开关，与主窗口读写同一份 `Preferences`。
///
/// 分五组：打开梭影 + 今日切换次数 / 顶部状态（版本 + 呼出方式，热键失败时附告警）/ 行为与统计 / 权限与更新 / 退出。
/// 每次打开菜单前（`menuWillOpen`）检查权限，缺权限时「权限与引导…」后附「（待授权）」。
@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    /// 自绘织梭图标失败时的回退。
    private static let fallbackSymbolNames = ["rectangle.on.rectangle.angled", "rectangle.on.rectangle"]

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let onShowPermissions: () -> Void
    private let onSameAppHotkeyChanged: (Bool) -> Void
    private let onCheckForUpdates: () -> Void
    private let onMenuWillOpen: () -> Void
    private let onOpenMainWindow: (MainPage) -> Void
    private let todayCount: () -> Int
    private var hotkeysFailed: Bool
    private var hotkeyFailedItem: NSMenuItem?
    private var permissionsItem: NSMenuItem?
    private var todayItem: NSMenuItem?
    private var pauseItem: NSMenuItem?
    private var launchAtLoginItem: NSMenuItem?
    private var toggleItems: [(NSMenuItem, () -> Bool)] = []

    init(
        hotkeysFailed: Bool = false,
        onShowPermissions: @escaping () -> Void,
        onSameAppHotkeyChanged: @escaping (Bool) -> Void,
        onCheckForUpdates: @escaping () -> Void,
        onMenuWillOpen: @escaping () -> Void = {},
        onOpenMainWindow: @escaping (MainPage) -> Void,
        todayCount: @escaping () -> Int
    ) {
        self.hotkeysFailed = hotkeysFailed
        self.onShowPermissions = onShowPermissions
        self.onSameAppHotkeyChanged = onSameAppHotkeyChanged
        self.onCheckForUpdates = onCheckForUpdates
        self.onMenuWillOpen = onMenuWillOpen
        self.onOpenMainWindow = onOpenMainWindow
        self.todayCount = todayCount
        super.init()
        configureButton()
        rebuildMenu()
    }

    func setHotkeysFailed(_ failed: Bool) {
        hotkeysFailed = failed
        hotkeyFailedItem?.isHidden = !failed
    }

    // MARK: NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === item.menu else { return }
        onMenuWillOpen()
        permissionsItem?.title = PermissionCenter.allGranted ? L10n.menuPermissions : L10n.menuPermissionsNeeded
        hotkeyFailedItem?.isHidden = !hotkeysFailed
        todayItem?.title = L10n.menuTodayCount(todayCount())
        pauseItem?.state = Preferences.statsPaused ? .on : .off
        LaunchAtLogin.shared.refresh()
        updateLaunchAtLoginItem()
        // 主窗口也能改这些开关：每次打开菜单按偏好重新打勾。
        for (menuItem, isOn) in toggleItems { menuItem.state = isOn() ? .on : .off }
    }

    // MARK: 图标

    private func configureButton() {
        guard let button = item.button else { return }
        if let image = Self.makeStatusIcon() {
            image.isTemplate = true
            button.image = image
            button.title = ""
        } else {
            item.length = NSStatusItem.variableLength
            button.image = nil
            button.title = L10n.appName
        }
    }

    private static func makeStatusIcon() -> NSImage? {
        if let shuttle = StatusIcon.make() { return shuttle }
        for name in fallbackSymbolNames {
            if let image = NSImage(systemSymbolName: name, accessibilityDescription: L10n.appName) {
                return image
            }
        }
        return nil
    }

    // MARK: 菜单

    private func rebuildMenu() {
        let menu = makeMenu(hotkeysFailed: hotkeysFailed)
        menu.delegate = self
        item.menu = menu
    }

    private func makeMenu(hotkeysFailed: Bool) -> NSMenu {
        let menu = NSMenu()
        toggleItems = []
        addWindowSection(to: menu)
        menu.addItem(.separator())
        addStatusSection(to: menu, hotkeysFailed: hotkeysFailed)
        menu.addItem(.separator())
        addBehaviorSection(to: menu)
        menu.addItem(.separator())
        addMaintenanceSection(to: menu)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: L10n.menuQuit, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    /// 「打开梭影…」（⌘,）与一行「今日切换 N 次」，点后者直接打开切换统计。
    private func addWindowSection(to menu: NSMenu) {
        let open = action(L10n.menuOpenMainWindow, #selector(openMainWindow))
        open.keyEquivalent = ","
        menu.addItem(open)
        let today = action(L10n.menuTodayCount(0), #selector(openStats))
        todayItem = today
        menu.addItem(today)
    }

    /// 顶部状态：「梭影 0.0.5 · ⌘Tab 呼出」，热键监听失败时下方仍显示告警。
    private func addStatusSection(to menu: NSMenu, hotkeysFailed: Bool) {
        menu.addItem(info(L10n.menuSummary(Self.versionString)))
        let failedItem = info(L10n.menuHotkeyFailed)
        failedItem.isHidden = !hotkeysFailed
        hotkeyFailedItem = failedItem
        menu.addItem(failedItem)
    }

    /// 行为与统计：列哪些窗口、同应用热键、暂停统计。
    private func addBehaviorSection(to menu: NSMenu) {
        menu.addItem(tracked(L10n.menuIncludeMinimized, #selector(toggleMinimized(_:))) { Preferences.includeMinimized })
        menu.addItem(tracked(L10n.menuIncludeHidden, #selector(toggleHidden(_:))) { Preferences.includeHiddenApps })
        menu.addItem(tracked(L10n.menuSameAppHotkey, #selector(toggleSameApp(_:))) { Preferences.sameAppHotkeyEnabled })
        let pause = toggle(L10n.menuPauseStats, #selector(togglePause(_:)), Preferences.statsPaused)
        pauseItem = pause
        menu.addItem(pause)
    }

    /// 权限、更新与开机启动。
    private func addMaintenanceSection(to menu: NSMenu) {
        let permissions = action(L10n.menuPermissions, #selector(showPermissions))
        permissionsItem = permissions
        menu.addItem(permissions)
        menu.addItem(action(L10n.menuCheckForUpdates, #selector(checkForUpdates)))
        menu.addItem(tracked(L10n.menuAutoCheckUpdates, #selector(toggleAutoCheckUpdates(_:))) {
            Preferences.automaticallyCheckForUpdates
        })
        let launchAtLogin = action(L10n.menuLaunchAtLogin, #selector(toggleLaunchAtLogin(_:)))
        launchAtLoginItem = launchAtLogin
        updateLaunchAtLoginItem()
        menu.addItem(launchAtLogin)
    }

    private func updateLaunchAtLoginItem() {
        guard let launchAtLoginItem else { return }
        switch LaunchAtLogin.shared.status {
        case .enabled:
            launchAtLoginItem.title = L10n.menuLaunchAtLogin
            launchAtLoginItem.state = .on
        case .requiresApproval:
            launchAtLoginItem.title = L10n.menuLaunchAtLoginApprovalNeeded
            launchAtLoginItem.state = .mixed
        case .disabled, .unavailable:
            launchAtLoginItem.title = L10n.menuLaunchAtLogin
            launchAtLoginItem.state = .off
        }
    }

    private static var versionString: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    }

    private func info(_ title: String) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        menuItem.isEnabled = false
        return menuItem
    }

    /// 跟着偏好打勾的开关：菜单每次打开时刷新一次状态。
    private func tracked(_ title: String, _ selector: Selector, isOn: @escaping () -> Bool) -> NSMenuItem {
        let menuItem = toggle(title, selector, isOn())
        toggleItems.append((menuItem, isOn))
        return menuItem
    }

    private func toggle(_ title: String, _ selector: Selector, _ isOn: Bool) -> NSMenuItem {
        let menuItem = action(title, selector)
        menuItem.state = isOn ? .on : .off
        return menuItem
    }

    private func action(_ title: String, _ selector: Selector) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        menuItem.target = self
        return menuItem
    }

    @objc private func toggleMinimized(_ sender: NSMenuItem) {
        Preferences.includeMinimized.toggle()
        sender.state = Preferences.includeMinimized ? .on : .off
    }

    @objc private func toggleHidden(_ sender: NSMenuItem) {
        Preferences.includeHiddenApps.toggle()
        sender.state = Preferences.includeHiddenApps ? .on : .off
    }

    @objc private func toggleSameApp(_ sender: NSMenuItem) {
        Preferences.sameAppHotkeyEnabled.toggle()
        sender.state = Preferences.sameAppHotkeyEnabled ? .on : .off
        onSameAppHotkeyChanged(Preferences.sameAppHotkeyEnabled)
    }

    @objc private func togglePause(_ sender: NSMenuItem) {
        Preferences.statsPaused.toggle()
        sender.state = Preferences.statsPaused ? .on : .off
    }

    @objc private func openMainWindow() {
        onOpenMainWindow(.stats)
    }

    @objc private func openStats() {
        onOpenMainWindow(.stats)
    }

    @objc private func showPermissions() {
        onShowPermissions()
    }

    @objc private func checkForUpdates() {
        onCheckForUpdates()
    }

    @objc private func toggleAutoCheckUpdates(_ sender: NSMenuItem) {
        Preferences.automaticallyCheckForUpdates.toggle()
        sender.state = Preferences.automaticallyCheckForUpdates ? .on : .off
    }

    @objc private func toggleLaunchAtLogin(_ sender: NSMenuItem) {
        let login = LaunchAtLogin.shared
        login.refresh()
        switch LaunchAtLoginCoordinator.menuAction(for: login.status) {
        case .openSystemSettings:
            login.openSystemSettings()
        case .setEnabled(let enabled):
            let outcome = login.setEnabled(enabled)
            updateLaunchAtLoginItem()
            switch outcome {
            case .updated(.requiresApproval):
                showLaunchAtLoginAlert(
                    title: L10n.menuLaunchAtLoginApprovalNeeded,
                    message: L10n.launchAtLoginRequiresApproval,
                    style: .informational
                )
            case .updated:
                break
            case .failed(_, let message):
                showLaunchAtLoginAlert(
                    title: L10n.launchAtLoginErrorTitle,
                    message: "\(message)\n\n\(L10n.launchAtLoginErrorHint)",
                    style: .warning
                )
            }
        }
    }

    private func showLaunchAtLoginAlert(title: String, message: String, style: NSAlert.Style) {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L10n.launchAtLoginOpenSettings)
        alert.addButton(withTitle: L10n.updateOK)
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            LaunchAtLogin.shared.openSystemSettings()
        }
    }
}
