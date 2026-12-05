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
    /// - 签名包优先于内置包：内置包只是兜底，UI 单独更新后以签名包为准。
    public static func candidates(
        isDebugBuild: Bool,
        hasDevelopmentBundle: Bool,
        hasPackage: Bool,
        hasBundled: Bool
    ) -> [UISource] {
        var sources: [UISource] = []
        if isDebugBuild && hasDevelopmentBundle { sources.append(.development) }
        if hasPackage { sources.append(.package) }
        if hasBundled { sources.append(.bundled) }
        return sources
    }
}
