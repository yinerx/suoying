import AppKit
import SwitcherCore

/// 菜单栏图标与菜单。MVP 的全部设置都在这里，不做单独的设置窗口。
///
/// 分四组：顶部状态（版本 + 呼出方式，热键失败时附告警）/ 行为与风格 / 权限与更新 / 退出。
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
    private var hotkeysFailed: Bool
    private var hotkeyFailedItem: NSMenuItem?
    private var permissionsItem: NSMenuItem?

    init(
        hotkeysFailed: Bool = false,
        onShowPermissions: @escaping () -> Void,
        onSameAppHotkeyChanged: @escaping (Bool) -> Void,
        onCheckForUpdates: @escaping () -> Void,
        onMenuWillOpen: @escaping () -> Void = {}
    ) {
        self.hotkeysFailed = hotkeysFailed
        self.onShowPermissions = onShowPermissions
        self.onSameAppHotkeyChanged = onSameAppHotkeyChanged
        self.onCheckForUpdates = onCheckForUpdates
        self.onMenuWillOpen = onMenuWillOpen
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
        addStatusSection(to: menu, hotkeysFailed: hotkeysFailed)
        menu.addItem(.separator())
        addBehaviorSection(to: menu)
        menu.addItem(.separator())
        addMaintenanceSection(to: menu)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: L10n.menuQuit, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    /// 顶部状态：「梭影 0.0.5 · ⌘Tab 呼出」，热键监听失败时下方仍显示告警。
    private func addStatusSection(to menu: NSMenu, hotkeysFailed: Bool) {
        menu.addItem(info(L10n.menuSummary(Self.versionString)))
        let failedItem = info(L10n.menuHotkeyFailed)
        failedItem.isHidden = !hotkeysFailed
        hotkeyFailedItem = failedItem
        menu.addItem(failedItem)
    }

    /// 行为与风格：列哪些窗口、同应用热键、面板风格。
    private func addBehaviorSection(to menu: NSMenu) {
        menu.addItem(toggle(L10n.menuIncludeMinimized, #selector(toggleMinimized(_:)), Preferences.includeMinimized))
        menu.addItem(toggle(L10n.menuIncludeHidden, #selector(toggleHidden(_:)), Preferences.includeHiddenApps))
        menu.addItem(toggle(L10n.menuSameAppHotkey, #selector(toggleSameApp(_:)), Preferences.sameAppHotkeyEnabled))
        menu.addItem(panelStyleItem())
        menu.addItem(toggle(L10n.menuNshEngine, #selector(toggleNshEngine(_:)), Preferences.uiEngine == .nsh))
    }

    /// 权限与更新。
    private func addMaintenanceSection(to menu: NSMenu) {
        let permissions = action(L10n.menuPermissions, #selector(showPermissions))
        permissionsItem = permissions
        menu.addItem(permissions)
        menu.addItem(action(L10n.menuCheckForUpdates, #selector(checkForUpdates)))
        menu.addItem(toggle(
            L10n.menuAutoCheckUpdates, #selector(toggleAutoCheckUpdates(_:)), Preferences.automaticallyCheckForUpdates
        ))
    }

    private static var versionString: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    }

    private func info(_ title: String) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        menuItem.isEnabled = false
        return menuItem
    }

    /// 「面板风格」子菜单：液态玻璃 / 宣纸二选一，下次呼出面板时生效。
    private func panelStyleItem() -> NSMenuItem {
        let submenu = NSMenu()
        let choices: [(PanelStyle, String)] = [
            (.liquidGlass, L10n.menuPanelStyleGlass),
            (.paper, L10n.menuPanelStylePaper)
        ]
        for (style, title) in choices {
            let menuItem = toggle(title, #selector(choosePanelStyle(_:)), Preferences.panelStyle == style)
            menuItem.representedObject = style.rawValue
            submenu.addItem(menuItem)
        }
        let parent = NSMenuItem(title: L10n.menuPanelStyle, action: nil, keyEquivalent: "")
        parent.submenu = submenu
        return parent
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

    @objc private func choosePanelStyle(_ sender: NSMenuItem) {
        Preferences.panelStyle = PanelStyle(storedValue: sender.representedObject as? String)
        for sibling in sender.menu?.items ?? [] {
            sibling.state = (sibling.representedObject as? String) == Preferences.panelStyle.rawValue ? .on : .off
        }
    }

    /// nsh 界面（实验）：面板创建后不再更换界面实现，所以重启后生效。
    @objc private func toggleNshEngine(_ sender: NSMenuItem) {
        Preferences.uiEngine = Preferences.uiEngine == .nsh ? .swiftUI : .nsh
        sender.state = Preferences.uiEngine == .nsh ? .on : .off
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
}
