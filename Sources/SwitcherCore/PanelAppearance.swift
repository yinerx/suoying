/// 切换面板的外观决策：系统无障碍设置 → 实际渲染方式。
/// 面板只有液态玻璃「凝露」一种风格（宣纸风格已移除，旧偏好里存的 `panelStyle` 不再读取）。
/// 只做决定，不碰 SwiftUI / AppKit；具体颜色、玻璃、动画在 App 侧。

/// 动效强度。系统开启「减少动态效果」时为 `.reduced`。
public enum PanelMotion: Equatable, Sendable {
    /// 选中卡片抬起放大（或玻璃光晕流动）、朱砂短横印弹性伸缩，玻璃托盘 materialize 出现 / 消失，缩略图淡入。
    case fluid
    /// 不缩放、不抬起、短横印与选中态即时切换，出现 / 消失只做短暂淡入淡出。
    case reduced
}

public struct PanelAppearance: Equatable, Sendable {
    /// 系统开启「增强对比度」：描边与次级文字加深。
    public let increasedContrast: Bool
    /// 「减少透明度」或「增强对比度」：未选中卡片保持不透明、角标衬底改为实色。
    public let prefersSolidFills: Bool
    public let motion: PanelMotion
    /// 未选中卡片缩略图的不透明度。
    public let unselectedOpacity: Double
    /// 未选中卡片缩略图的饱和度：不再变淡时改用降饱和区分选中与否。
    public let unselectedSaturation: Double
    /// 未选中卡片缩略图的缩放。
    public let unselectedScale: Double
    /// 选中卡片缩略图的缩放。
    public let selectedScale: Double
    /// 选中卡片缩略图向上抬起的距离（pt）。
    public let selectedLift: Double
    /// 选中缩略图的描边宽度（pt）。选中项由玻璃光晕标出，缩略图只用发丝描边。
    public let selectedStrokeWidth: Double
    /// 未选中缩略图的发丝描边宽度（pt）。
    public let unselectedStrokeWidth: Double

    public init(
        increasedContrast: Bool,
        prefersSolidFills: Bool,
        motion: PanelMotion,
        unselectedOpacity: Double,
        unselectedSaturation: Double,
        unselectedScale: Double,
        selectedScale: Double,
        selectedLift: Double,
        selectedStrokeWidth: Double,
        unselectedStrokeWidth: Double
    ) {
        self.increasedContrast = increasedContrast
        self.prefersSolidFills = prefersSolidFills
        self.motion = motion
        self.unselectedOpacity = unselectedOpacity
        self.unselectedSaturation = unselectedSaturation
        self.unselectedScale = unselectedScale
        self.selectedScale = selectedScale
        self.selectedLift = selectedLift
        self.selectedStrokeWidth = selectedStrokeWidth
        self.unselectedStrokeWidth = unselectedStrokeWidth
    }

    /// 平常未选中卡片变淡到的程度（底层有托盘衬托，保持较高清晰度）。
    public static let fadedOpacity = 0.86
    /// 不允许变淡时（减少透明度 / 增强对比度）未选中卡片的饱和度。
    public static let mutedSaturation = 0.5
    /// 已收起（最小化）窗口缩略图的饱和度。
    public static let minimizedSaturation = 0.28
    public static let shrunkScale = 0.97
    public static let selectedStroke = 2.0
    public static let boldSelectedStroke = 2.4
    public static let hairlineStroke = 1.0
    public static let boldHairlineStroke = 1.5

    /// 选中卡片外包一圈玻璃光晕（类似系统 ⌘Tab），缩略图不抬起、不放大。
    public static func resolve(
        reduceTransparency: Bool, increaseContrast: Bool, reduceMotion: Bool
    ) -> PanelAppearance {
        let fluid = !reduceMotion
        let keepsOpaque = reduceTransparency || increaseContrast
        return PanelAppearance(
            increasedContrast: increaseContrast,
            prefersSolidFills: keepsOpaque,
            motion: fluid ? .fluid : .reduced,
            unselectedOpacity: keepsOpaque ? 1 : fadedOpacity,
            unselectedSaturation: keepsOpaque ? mutedSaturation : 1,
            unselectedScale: fluid ? shrunkScale : 1,
            selectedScale: 1,
            selectedLift: 0,
            selectedStrokeWidth: keepsOpaque ? boldSelectedStroke : selectedStroke,
            unselectedStrokeWidth: keepsOpaque ? boldHairlineStroke : hairlineStroke
        )
    }

    /// 缩略图实际使用的饱和度：已收起的窗口始终压到 `minimizedSaturation`，
    /// 未选中卡片在不允许变淡时再取两者较低者。
    public func thumbnailSaturation(isSelected: Bool, isMinimized: Bool) -> Double {
        let base = isMinimized ? Self.minimizedSaturation : 1
        return isSelected ? base : min(base, unselectedSaturation)
    }
}
