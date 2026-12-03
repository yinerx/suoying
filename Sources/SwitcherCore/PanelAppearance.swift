/// 切换面板的外观决策：用户偏好的面板风格 + 系统无障碍设置 → 实际渲染方式。
/// 只做决定，不碰 SwiftUI / AppKit；具体颜色、玻璃、动画在 App 侧。
public enum PanelStyle: String, CaseIterable, Sendable {
    /// macOS 26 起的 Liquid Glass：透明窗口里只有少量小玻璃。
    case liquidGlass
    /// 「宣纸」：不透明纸色整块底子。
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
    /// 浮光叠檐液态玻璃：整块暮色石英调玻璃托盘承托内容，卡片名签、「印」、聚焦条与提示条使用上层小玻璃。
    /// 「减少透明度」时仍是玻璃，由系统把玻璃变得更磨砂。
    case glass
    /// 不透明纸色整块底子，不用任何材质模糊。
    case paper
}

/// 动效强度。系统开启「减少动态效果」时为 `.reduced`。
public enum PanelMotion: Equatable, Sendable {
    /// 选中标记弹性流动，玻璃 materialize 出现 / 消失，未选中卡片缩小、选中卡片抬起。
    case fluid
    /// 不缩放、不抬起、选中标记直接跳到新位置，出现 / 消失只做短暂淡入淡出。
    case reduced
}

public struct PanelAppearance: Equatable, Sendable {
    public let surface: PanelSurface
    /// 系统开启「增强对比度」：加粗缩略图描边（内容层，不碰玻璃）。
    public let increasedContrast: Bool
    public let motion: PanelMotion
    /// 未选中卡片缩略图的不透明度。只作用在缩略图上，不包住玻璃。
    public let unselectedOpacity: Double
    /// 未选中卡片缩略图的饱和度：不再变淡时改用降饱和区分选中与否。
    public let unselectedSaturation: Double
    /// 未选中卡片缩略图的缩放。
    public let unselectedScale: Double
    /// 选中卡片缩略图向上抬起的距离（pt）。
    public let selectedLift: Double

    public init(
        surface: PanelSurface,
        increasedContrast: Bool,
        motion: PanelMotion,
        unselectedOpacity: Double,
        unselectedSaturation: Double,
        unselectedScale: Double,
        selectedLift: Double
    ) {
        self.surface = surface
        self.increasedContrast = increasedContrast
        self.motion = motion
        self.unselectedOpacity = unselectedOpacity
        self.unselectedSaturation = unselectedSaturation
        self.unselectedScale = unselectedScale
        self.selectedLift = selectedLift
    }

    /// 平常未选中卡片变淡到的程度（底层有托盘衬托，保持较高清晰度）。
    public static let fadedOpacity = 0.86
    /// 不允许变淡时（减少透明度 / 增强对比度）未选中卡片的饱和度。
    public static let mutedSaturation = 0.5
    public static let shrunkScale = 0.955
    public static let liftDistance = 5.0

    public static func resolve(
        style: PanelStyle, reduceTransparency: Bool, increaseContrast: Bool, reduceMotion: Bool
    ) -> PanelAppearance {
        let motion: PanelMotion = reduceMotion ? .reduced : .fluid
        let keepsOpaque = reduceTransparency || increaseContrast
        return PanelAppearance(
            surface: surface(for: style),
            increasedContrast: increaseContrast,
            motion: motion,
            unselectedOpacity: keepsOpaque ? 1 : fadedOpacity,
            unselectedSaturation: keepsOpaque ? mutedSaturation : 1,
            unselectedScale: motion == .fluid ? shrunkScale : 1,
            selectedLift: motion == .fluid ? liftDistance : 0
        )
    }

    private static func surface(for style: PanelStyle) -> PanelSurface {
        switch style {
        case .liquidGlass: return .glass
        case .paper: return .paper
        }
    }
}
