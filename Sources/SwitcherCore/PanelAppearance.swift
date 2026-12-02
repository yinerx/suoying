/// 切换面板的外观决策：用户偏好的面板风格 + 系统无障碍设置 → 实际渲染方式。
/// 只做决定，不碰 SwiftUI / AppKit；具体颜色、描边在 App 侧的 Theme 里。
public enum PanelStyle: String, CaseIterable, Sendable {
    /// macOS 26 Liquid Glass。
    case liquidGlass
    /// 半透明「宣纸」：材质 + 纸色叠层（MVP 原样式）。
    case paper

    /// 默认用液态玻璃：最低系统就是 macOS 26，与系统界面一致；宣纸在菜单里一键切回。
    public static let defaultStyle: PanelStyle = .liquidGlass

    /// 从 UserDefaults 里存的字符串还原；缺失或认不出的值回到默认。
    public init(storedValue: String?) {
        self = storedValue.flatMap(PanelStyle.init(rawValue:)) ?? Self.defaultStyle
    }
}

/// 面板底子的实际画法。
public enum PanelSurface: Equatable, Sendable {
    case glass
    case translucentPaper
    /// 不透明纸色：系统开启「减少透明度」时使用，不论用户选了哪种风格。
    case solidPaper
}

public struct PanelAppearance: Equatable, Sendable {
    public let surface: PanelSurface
    /// 系统开启「增强对比度」：加粗描边、提高未选中卡片的不透明度。
    public let increasedContrast: Bool

    public init(surface: PanelSurface, increasedContrast: Bool) {
        self.surface = surface
        self.increasedContrast = increasedContrast
    }

    public static func resolve(
        style: PanelStyle, reduceTransparency: Bool, increaseContrast: Bool
    ) -> PanelAppearance {
        PanelAppearance(
            surface: surface(style: style, reduceTransparency: reduceTransparency),
            increasedContrast: increaseContrast
        )
    }

    private static func surface(style: PanelStyle, reduceTransparency: Bool) -> PanelSurface {
        if reduceTransparency { return .solidPaper }
        switch style {
        case .liquidGlass: return .glass
        case .paper: return .translucentPaper
        }
    }
}
