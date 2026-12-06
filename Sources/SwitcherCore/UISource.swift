/// 切换面板用哪套界面实现。
public enum UIEngine: String, CaseIterable, Sendable {
    /// 原有的 SwiftUI 视图（`App/Sources/Switcher/SwitcherViews.swift` 等）。
    case swiftUI = "swiftui"
    /// nsh 界面（`ui/`，TSX），经 `bridge/` 嵌进同一个 NSPanel。
    case nsh

    /// 迁移完成前默认仍是 SwiftUI；nsh 在菜单或 `defaults write io.github.yinerx.suoying uiEngine nsh` 打开。
    public static let defaultEngine: UIEngine = .swiftUI

    public init(storedValue: String?) {
        self = storedValue.flatMap(UIEngine.init(rawValue:)) ?? Self.defaultEngine
    }
}

/// nsh 界面包从哪里来。
public enum UISource: String, Equatable, Sendable {
    /// 开发目录里 `tools/install-ui-dev.sh` 写的源码包（未签名，只有 Debug 构建读）。
    case development
    /// Application Support 里已安装的签名包（`.nshpkg`，用内置根公钥校验）：UI 单独更新，不换 App。
    case package
    /// App 自带、随 App 一起签名的兜底包（`Contents/Resources/ui/`）。
    case bundled
}

public enum UISourcePolicy {
    /// 按优先级列出要尝试的来源，宿主逐个尝试，前一个加载失败就退到下一个。
    ///
    /// - Release 构建不读开发目录：那里的文件谁都能改，而这个进程有辅助功能权限。
    /// - 已安装的签名包只有比 App 自带的新才用：App 更新后自带的界面更新，旧的单独包就让位。
    ///   自带包的 build 读不到时（旧构建没写 build.json）仍优先签名包。
    /// - `packageBuild` 为 nil 表示没有可用的签名包（没装，或 App 里没有根公钥）。
    public static func candidates(
        isDebugBuild: Bool,
        hasDevelopmentBundle: Bool,
        packageBuild: Int?,
        hasBundled: Bool,
        bundledBuild: Int?
    ) -> [UISource] {
        var sources: [UISource] = []
        if isDebugBuild && hasDevelopmentBundle { sources.append(.development) }
        if let packageBuild, !hasBundled || packageBuild > (bundledBuild ?? -1) { sources.append(.package) }
        if hasBundled { sources.append(.bundled) }
        return sources
    }
}
