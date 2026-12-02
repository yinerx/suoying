import AppKit

/// 菜单栏图标与菜单。MVP 的全部设置都在这里，不做单独的设置窗口。
@MainActor
final class StatusMenuController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let onShowPermissions: () -> Void
    private let onSameAppHotkeyChanged: (Bool) -> Void

    init(
        hotkeysFailed: Bool,
        onShowPermissions: @escaping () -> Void,
        onSameAppHotkeyChanged: @escaping (Bool) -> Void
    ) {
        self.onShowPermissions = onShowPermissions
        self.onSameAppHotkeyChanged = onSameAppHotkeyChanged
        super.init()
        item.button?.image = NSImage(
            systemSymbolName: "rectangle.on.rectangle.angled", accessibilityDescription: L10n.appName
        )
        item.menu = makeMenu(hotkeysFailed: hotkeysFailed)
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
        menu.addItem(action(L10n.menuPermissions, #selector(showPermissions)))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: L10n.menuQuit, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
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

    @objc private func showPermissions() {
        onShowPermissions()
    }
}
