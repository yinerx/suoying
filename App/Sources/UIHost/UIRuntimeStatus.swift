import SwitcherCore

/// 切换面板此刻用的是哪套 nsh 界面：菜单顶部的界面版本行、手动「检查更新…」的提示都读这里。
/// 由 `NshSwitcherHost` 在每次加载后写入。
@MainActor
enum UIRuntimeStatus {
    /// 这次启动时切换面板想用 nsh 界面（菜单开关改了要重启才生效，所以以启动时为准）。
    static var nshRequested = false

    /// nil：没用 nsh 界面，或者所有来源都没加载成功（面板退回了 SwiftUI）。
    static var loadedSource: UISource?

    /// 正在用的界面版本；读不到版本文件时为 nil。
    static var loadedVersion: UIPackageVersion? {
        loadedSource.flatMap(UIPackageStore.version(of:))
    }
}
