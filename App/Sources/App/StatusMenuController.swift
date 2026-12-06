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
    private var uiVersionItem: NSMenuItem?
    #if DEBUG
    private var uiDevStatusItem: NSMenuItem?
    #endif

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
        refreshUIVersion()
        #if DEBUG
        refreshUIDevStatus()
        #endif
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
        let uiVersion = info("")
        uiVersionItem = uiVersion
        menu.addItem(uiVersion)
        refreshUIVersion()
    }

    /// 「界面 0.2.0（build 3）· 已单独更新」：只在这次启动用了 nsh 界面时显示。
    private func refreshUIVersion() {
        let text = Self.uiVersionText()
        uiVersionItem?.title = text ?? ""
        uiVersionItem?.isHidden = text == nil
    }

    private static func uiVersionText() -> String? {
        guard UIRuntimeStatus.nshRequested else { return nil }
        guard let source = UIRuntimeStatus.loadedSource else { return L10n.menuUIFallback }
        guard let version = UIRuntimeStatus.loadedVersion else { return L10n.menuUIUnknownVersion }
        return L10n.menuUIVersion(version.version, version.build, sourceLabel(source))
    }

    private static func sourceLabel(_ source: UISource) -> String {
        switch source {
        case .bundled: return L10n.menuUISourceBundled
        case .package: return L10n.menuUISourcePackage
        case .development: return L10n.menuUISourceDevelopment
        }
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
        #if DEBUG
        menu.addItem(uiDevItem())
        #endif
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

#if DEBUG
// MARK: - 界面开发（Debug）

/// 「界面开发」子菜单：自动重建开关、立即重建、构建日志、重启，以及一行状态。
/// 改 `ui/` 的 TSX 后不用敲命令：开着自动重建，保存后一两秒面板就换上新界面。
extension StatusMenuController {
    fileprivate func uiDevItem() -> NSMenuItem {
        let builder = UIDevBuilder.shared
        let submenu = NSMenu()
        let status = info("")
        uiDevStatusItem = status
        submenu.addItem(status)
        submenu.addItem(.separator())
        let auto = toggle(L10n.menuUIDevAutoBuild, #selector(toggleUIDevAutoBuild(_:)), builder.autoBuild)
        let buildNow = action(L10n.menuUIDevBuildNow, #selector(buildUINow))
        buildNow.keyEquivalent = "r"
        for item in [auto, buildNow] {
            item.isEnabled = builder.isAvailable
            submenu.addItem(item)
        }
        submenu.addItem(action(L10n.menuUIDevShowLog, #selector(showUIBuildLog)))
        submenu.addItem(.separator())
        submenu.addItem(action(L10n.menuUIDevRelaunch, #selector(relaunchApp)))
        submenu.autoenablesItems = false

        let parent = NSMenuItem(title: L10n.menuUIDev, action: nil, keyEquivalent: "")
        parent.submenu = submenu
        builder.onStatusChange = { [weak self] in self?.refreshUIDevStatus() }
        refreshUIDevStatus()
        return parent
    }

    fileprivate func refreshUIDevStatus() {
        uiDevStatusItem?.title = Self.uiDevStatusText()
    }

    private static func uiDevStatusText() -> String {
        let builder = UIDevBuilder.shared
        guard builder.isAvailable else { return L10n.menuUIDevNoSource }
        let time = { (date: Date) in date.formatted(date: .omitted, time: .standard) }
        switch builder.status {
        case .building: return L10n.menuUIDevBuilding
        case let .succeeded(date, seconds):
            return Preferences.uiEngine == .nsh ? L10n.menuUIDevSucceeded(time(date), seconds) : L10n.menuUIDevEngineOff
        case let .failed(date, message): return L10n.menuUIDevFailed(time(date), message)
        case .idle: return Preferences.uiEngine == .nsh ? L10n.menuUIDevIdle : L10n.menuUIDevEngineOff
        }
    }

    @objc fileprivate func toggleUIDevAutoBuild(_ sender: NSMenuItem) {
        UIDevBuilder.shared.autoBuild.toggle()
        sender.state = UIDevBuilder.shared.autoBuild ? .on : .off
    }

    @objc fileprivate func buildUINow() {
        UIDevBuilder.shared.build()
    }

    @objc fileprivate func showUIBuildLog() {
        let url = UIDevBuilder.logFile
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([url.deletingLastPathComponent()])
        }
    }

    @objc fileprivate func relaunchApp() {
        PermissionCenter.relaunch()
    }
}
#endif
