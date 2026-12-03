import AppKit
import SwitcherCore

/// 菜单栏图标与菜单。MVP 的全部设置都在这里，不做单独的设置窗口。
@MainActor
final class StatusMenuController: NSObject {
    private static let statusSymbolNames = ["rectangle.on.rectangle.angled", "rectangle.on.rectangle"]

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let onShowPermissions: () -> Void
    private let onSameAppHotkeyChanged: (Bool) -> Void
    private let onCheckForUpdates: () -> Void
    private var hotkeysFailed: Bool

    init(
        hotkeysFailed: Bool = false,
        onShowPermissions: @escaping () -> Void,
        onSameAppHotkeyChanged: @escaping (Bool) -> Void,
        onCheckForUpdates: @escaping () -> Void
    ) {
        self.hotkeysFailed = hotkeysFailed
        self.onShowPermissions = onShowPermissions
        self.onSameAppHotkeyChanged = onSameAppHotkeyChanged
        self.onCheckForUpdates = onCheckForUpdates
        super.init()
        configureButton()
        item.menu = makeMenu(hotkeysFailed: hotkeysFailed)
    }

    func setHotkeysFailed(_ failed: Bool) {
        guard hotkeysFailed != failed else { return }
        hotkeysFailed = failed
        item.menu = makeMenu(hotkeysFailed: failed)
    }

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
        for name in statusSymbolNames {
            if let image = NSImage(systemSymbolName: name, accessibilityDescription: L10n.appName) {
                return image
            }
        }
        return nil
    }

    private func makeMenu(hotkeysFailed: Bool) -> NSMenu {
        let menu = NSMenu()
        let hint = NSMenuItem(title: hotkeysFailed ? L10n.menuHotkeyFailed : L10n.menuHotkeyHint, action: nil, keyEquivalent: "")
        hint.isEnabled = false
        menu.addItem(hint)
        menu.addItem(.separator())
        menu.addItem(toggle(L10n.menuIncludeMinimized, #selector(toggleMinimized(_:)), Preferences.includeMinimized))
        menu.addItem(toggle(L10n.menuIncludeHidden, #selector(toggleHidden(_:)), Preferences.includeHiddenApps))
        menu.addItem(toggle(L10n.menuSameAppHotkey, #selector(toggleSameApp(_:)), Preferences.sameAppHotkeyEnabled))
        menu.addItem(.separator())
        menu.addItem(panelStyleItem())
        menu.addItem(.separator())
        menu.addItem(action(L10n.menuPermissions, #selector(showPermissions)))
        menu.addItem(.separator())
        menu.addItem(action(L10n.menuCheckForUpdates, #selector(checkForUpdates)))
        menu.addItem(toggle(
            L10n.menuAutoCheckUpdates, #selector(toggleAutoCheckUpdates(_:)), Preferences.automaticallyCheckForUpdates
        ))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: L10n.menuQuit, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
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
