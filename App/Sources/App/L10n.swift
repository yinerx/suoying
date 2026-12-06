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
    static var menuSameAppHotkey: String { tr("menu.sameAppHotkey", "启用 ⌘` 切换同一应用的窗口") }
    /// 菜单顶部汇总行，如「梭影 0.0.5 · ⌘Tab 呼出」。
    static func menuSummary(_ version: String) -> String {
        String(format: tr("menu.summary", "梭影 %@ · ⌘Tab 呼出"), version)
    }
    /// 菜单顶部第二行：切换面板正在用的 nsh 界面版本与来源。
    static func menuUIVersion(_ version: String, _ build: Int, _ source: String) -> String {
        String(format: tr("menu.uiVersion", "界面 %@（build %@）· %@"), version, String(build), source)
    }
    static var menuUISourceBundled: String { tr("menu.uiSource.bundled", "随 App 自带") }
    static var menuUISourcePackage: String { tr("menu.uiSource.package", "已单独更新") }
    static var menuUISourceDevelopment: String { tr("menu.uiSource.development", "开发目录") }
    static var menuUIUnknownVersion: String { tr("menu.uiVersion.unknown", "界面（版本未知）") }
    static var menuUIFallback: String { tr("menu.uiFallback", "nsh 界面没能加载，正在用 SwiftUI 版") }
    /// 打开菜单时缺少权限，「权限与引导…」后附状态提示。
    static var menuPermissionsNeeded: String { tr("menu.permissionsNeeded", "权限与引导…（待授权）") }
    static var menuPanelStyle: String { tr("menu.panelStyle", "面板风格") }
    static var menuPanelStyleGlass: String { tr("menu.panelStyle.glass", "液态玻璃") }
    static var menuPanelStylePaper: String { tr("menu.panelStyle.paper", "宣纸") }
    static var menuNshEngine: String { tr("menu.nshEngine", "nsh 界面（实验，重启后生效）") }
    // 界面开发（只有 Debug 构建显示）
    static var menuUIDev: String { tr("menu.uiDev", "界面开发") }
    static var menuUIDevAutoBuild: String { tr("menu.uiDev.autoBuild", "源码改动后自动重建") }
    static var menuUIDevBuildNow: String { tr("menu.uiDev.buildNow", "立即重建界面") }
    static var menuUIDevShowLog: String { tr("menu.uiDev.showLog", "查看构建日志") }
    static var menuUIDevRelaunch: String { tr("menu.uiDev.relaunch", "重启梭影") }
    static var menuUIDevNoSource: String { tr("menu.uiDev.noSource", "找不到 ui/ 源码（Debug 版要在构建它的 Mac 上运行）") }
    static var menuUIDevEngineOff: String { tr("menu.uiDev.engineOff", "nsh 界面没开：勾上上面的开关并重启后才看得到") }
    static var menuUIDevIdle: String { tr("menu.uiDev.idle", "等待源码改动") }
    static var menuUIDevBuilding: String { tr("menu.uiDev.building", "正在重建…") }
    static func menuUIDevSucceeded(_ time: String, _ seconds: Double) -> String {
        String(format: tr("menu.uiDev.succeeded", "%@ 重建完成（%.1f 秒），已换上"), time, seconds)
    }
    static func menuUIDevFailed(_ time: String, _ message: String) -> String {
        String(format: tr("menu.uiDev.failed", "%@ 重建失败：%@"), time, message)
    }
    static var menuCheckForUpdates: String { tr("menu.checkForUpdates", "检查更新…") }
    static var menuAutoCheckUpdates: String { tr("menu.autoCheckUpdates", "自动检查更新") }
    static var menuQuit: String { tr("menu.quit", "退出梭影") }
    static var menuHotkeyFailed: String { tr("menu.hotkeyFailed", "⚠︎ 快捷键监听未生效（请检查辅助功能权限或重启梭影）") }

    // 切换器面板
    static var switcherEmpty: String { tr("switcher.empty", "当前桌面没有可切换的窗口") }
    static var switcherScopeAll: String { tr("switcher.scope.all", "当前桌面全部窗口") }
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
    static var permPending: String { tr("perm.pending", "待授权") }
    static var permRequest: String { tr("perm.request", "请求授权") }
    static var permOpenSettings: String { tr("perm.openSettings", "打开系统设置") }
    static var onboardingRelaunchHint: String {
        tr("onboarding.relaunchHint", "在系统设置里勾选后，若状态没有变化或缩略图仍为空，请重新启动梭影。")
    }
    static var onboardingRelaunch: String { tr("onboarding.relaunch", "重新启动梭影") }
    static var onboardingReady: String { tr("onboarding.ready", "一切就绪，现在按住 ⌘ 再按 Tab 试试看") }
    static var onboardingDone: String { tr("onboarding.done", "完成") }

    // 检查更新
    static var updateChecking: String { tr("update.checking", "正在检查更新…") }
    static func updateDownloading(_ version: String) -> String {
        String(format: tr("update.downloading", "正在下载梭影 %@…"), version)
    }
    static func updateDownloadingUI(_ version: String) -> String {
        String(format: tr("update.ui.downloading", "梭影已是最新，正在下载新界面 %@…"), version)
    }
    static func updateUIInstalled(_ version: String, _ build: Int) -> String {
        String(format: tr("update.ui.installed", "界面已更新到 %@（build %@），已经换上。"), version, String(build))
    }
    static func updateUIInstalledButDevelopment(_ version: String, _ build: Int) -> String {
        String(
            format: tr("update.ui.installedDev", "界面 %@（build %@）已下载装好；Debug 版正在用开发目录的界面，所以面板不会换。"),
            version, String(build)
        )
    }
    static func updateUIUpToDate(_ version: String, _ build: Int) -> String {
        String(format: tr("update.ui.upToDate", "界面 %@（build %@）也是最新的。"), version, String(build))
    }
    static func updateUIFailed(_ version: String, _ reason: String) -> String {
        String(format: tr("update.ui.failed", "发现新界面 %@，但没能装上：%@"), version, reason)
    }
    static var updateUIRejectedReason: String {
        tr("update.ui.rejected", "这一版上次装上后没能正常显示，已经退回，不再自动安装。")
    }
    static var updateUpToDateTitle: String { tr("update.upToDate.title", "已是最新版本") }
    static func updateUpToDateMessage(_ version: String) -> String {
        String(format: tr("update.upToDate.message", "当前运行的梭影 %@ 已是最新版本。"), version)
    }
    static func updateAvailableTitle(_ version: String) -> String {
        String(format: tr("update.available.title", "发现新版本 %@"), version)
    }
    static func updateAvailableMessage(_ currentVersion: String) -> String {
        String(format: tr("update.available.message", "当前版本为 %@。以下是更新内容："), currentVersion)
    }
    static var updateNoChangelog: String { tr("update.noChangelog", "（暂无更新说明）") }
    static var updateAndRelaunch: String { tr("update.action.updateAndRelaunch", "更新并重启") }
    static var updateLater: String { tr("update.action.later", "以后再说") }
    static var updateCancel: String { tr("update.action.cancel", "取消") }
    static var updateOK: String { tr("update.action.ok", "好") }
    static func updateManualInstallTitle(_ version: String) -> String {
        String(format: tr("update.manualInstall.title", "梭影 %@ 无法自动替换，请手动安装"), version)
    }
    static func updateManualInstallNotWritableMessage(_ directory: String) -> String {
        String(
            format: tr(
                "update.manualInstall.notWritable",
                "新版已下载并准备好，但当前应用所在目录（%@）没有写入权限，无法自动替换。请在访达中将新的 Suoying.app 手动替换到原应用位置。"
            ),
            directory
        )
    }
    static var updateManualInstallLaunchFailedMessage: String {
        tr(
            "update.manualInstall.launchFailed",
            "新版已下载并准备好，但无法启动自动替换流程，请手动安装。请在访达中将新的 Suoying.app 替换到原应用位置。"
        )
    }
    static var updateBundleIDMismatchTitle: String {
        tr("update.bundleIDMismatch.title", "应用标识不一致，已取消安装")
    }
    static var updateBundleIDMismatchMessage: String {
        tr(
            "update.bundleIDMismatch.message",
            "下载的新版安装包的应用标识（Bundle Identifier）与当前应用不一致，不能自动替换。已删除下载的临时文件。"
        )
    }
    static var updateSignatureMismatchTitle: String {
        tr("update.signatureMismatch.title", "代码签名不一致，已取消安装")
    }
    static var updateSignatureMismatchMessage: String {
        tr(
            "update.signatureMismatch.message",
            "下载的新版安装包未通过代码签名校验（签名无效或与当前应用不是同一开发者身份），不能直接覆盖安装。已删除下载的临时文件。"
        )
    }
    static var updateRevealAndQuit: String { tr("update.action.revealAndQuit", "在访达中显示并退出") }
    static var updateReveal: String { tr("update.action.reveal", "仅在访达中显示") }
    static var updateFailedTitle: String { tr("update.failed.title", "检查更新失败") }
    static var updateDownloadFailedTitle: String { tr("update.downloadFailed.title", "下载或准备更新失败") }
    static var updateErrorNetwork: String {
        tr("update.error.network", "无法连接更新服务器（网络异常或连接超时），请检查网络后重试。")
    }
    static var updateErrorRateLimited: String {
        tr("update.error.rateLimited", "更新服务访问被拒绝或触发限流，请换个网络或稍后再试。")
    }
    static var updateErrorNotPublished: String {
        tr("update.error.notPublished", "当前还没有找到已发布的更新版本。")
    }
    static func updateErrorHTTP(_ statusCode: Int) -> String {
        String(format: tr("update.error.http", "更新服务器返回异常响应（HTTP %@），请稍后再试。"), String(statusCode))
    }
    static var updateErrorMalformed: String {
        tr("update.error.malformed", "更新信息格式异常，无法解析，请稍后再试。")
    }
    static var updateErrorNoManifest: String {
        tr("update.error.noManifest", "最新发布中缺少更新清单（latest.json），暂时无法判断是否已有新版。")
    }
    static var updateErrorUnknownVersion: String {
        tr("update.error.unknownVersion", "无法读取当前应用的版本号，无法比较更新。")
    }
    static var updateErrorChecksum: String {
        tr("update.error.checksum", "安装包校验和（SHA-256）不匹配，文件可能已损坏，已取消安装。")
    }
    static var updateErrorUnzip: String {
        tr("update.error.unzip", "无法解压更新包，或解压结果中未找到应用程序。")
    }
    static var updateErrorVersionMismatch: String {
        tr("update.error.versionMismatch", "下载的安装包版本号与更新清单不一致，已取消安装。")
    }
    static var updateErrorFileSystem: String {
        tr("update.error.fileSystem", "保存或处理更新文件时发生磁盘错误，请检查磁盘空间后重试。")
    }
}
