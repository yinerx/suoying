import Foundation

/// 界面文案。开发语言是简体中文（代码里的默认值），en.lproj 提供英文。
enum L10n {
    private static func tr(_ key: String, _ chinese: String) -> String {
        NSLocalizedString(key, tableName: nil, bundle: .main, value: chinese, comment: "")
    }

    static var appName: String { tr("app.name", "梭影") }

    // 菜单栏
    static var menuPermissions: String { tr("menu.permissions", "权限与引导…") }
    static var menuIncludeMinimized: String { tr("menu.includeMinimized", "包含已最小化的窗口") }
    static var menuIncludeHidden: String { tr("menu.includeHidden", "包含已隐藏应用的窗口") }
    static var menuSameAppHotkey: String { tr("menu.sameAppHotkey", "启用 ⌥` 切换同一应用的窗口") }
    static var menuHotkeyHint: String { tr("menu.hotkeyHint", "按住 ⌥ 再按 Tab 呼出") }
    static var menuPanelStyle: String { tr("menu.panelStyle", "面板风格") }
    static var menuPanelStyleGlass: String { tr("menu.panelStyle.glass", "液态玻璃") }
    static var menuPanelStylePaper: String { tr("menu.panelStyle.paper", "宣纸") }
    static var menuQuit: String { tr("menu.quit", "退出梭影") }
    static var menuHotkeyFailed: String { tr("menu.hotkeyFailed", "⚠︎ 快捷键注册失败（可能被其他应用占用）") }

    // 切换器面板
    static var switcherEmpty: String { tr("switcher.empty", "当前桌面没有可切换的窗口") }
    static var switcherHint: String { tr("switcher.hint", "松开 ⌥ 前往 · Tab / ← → 挑选 · Esc 作罢") }
    static var switcherMinimized: String { tr("switcher.minimized", "已收起") }

    // 权限引导
    static var onboardingWindowTitle: String { tr("onboarding.windowTitle", "梭影 · 权限") }
    static var onboardingTitle: String { tr("onboarding.title", "欢迎使用梭影") }
    static var onboardingSubtitle: String {
        tr("onboarding.subtitle", "梭影需要两项系统权限，才能列出、预览并切换到其他应用的窗口。")
    }
    static var permAccessibilityTitle: String { tr("perm.ax.title", "辅助功能") }
    static var permAccessibilityDetail: String {
        tr("perm.ax.detail", "用于读取窗口列表与标题、把选中的窗口提到最前。没有它，切换器无法工作。")
    }
    static var permScreenTitle: String { tr("perm.screen.title", "屏幕录制") }
    static var permScreenDetail: String {
        tr("perm.screen.detail", "仅用于在本机生成窗口缩略图，画面不会保存或上传。未授权时只显示应用图标。")
    }
    static var permGranted: String { tr("perm.granted", "已授权") }
    static var permMissing: String { tr("perm.missing", "未授权") }
    static var permRequest: String { tr("perm.request", "请求授权") }
    static var permOpenSettings: String { tr("perm.openSettings", "打开系统设置") }
    static var onboardingRelaunchHint: String {
        tr("onboarding.relaunchHint", "在系统设置里勾选后，若状态没有变化或缩略图仍为空，请重新启动梭影。")
    }
    static var onboardingRelaunch: String { tr("onboarding.relaunch", "重新启动梭影") }
    static var onboardingDone: String { tr("onboarding.done", "完成") }
}
