/// 切换面板的外观决策：用户偏好的面板风格 + 系统无障碍设置 → 实际渲染方式。
/// 只做决定，不碰 SwiftUI / AppKit；具体颜色、玻璃、动画在 App 侧。
public enum PanelStyle: String, CaseIterable, Sendable {
    /// macOS 26 起的 Liquid Glass：一整块随系统外观自适应的玻璃托盘。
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
    /// 「凝露」液态玻璃：一整块清透折光边 + 凝实磨砂芯的玻璃托盘，
    /// 选中卡片外包一圈随选中项流动的玻璃光晕；聚焦栏、提示条与缩略图都是内容层。
    /// 「减少透明度」时仍是玻璃，由系统把玻璃变得更磨砂。
    case glass
    /// 不透明纸色整块底子，不用任何材质模糊。
    case paper
}

/// 动效强度。系统开启「减少动态效果」时为 `.reduced`。
public enum PanelMotion: Equatable, Sendable {
    /// 选中卡片抬起放大（或玻璃光晕流动）、朱砂短横印弹性伸缩，玻璃托盘 materialize 出现 / 消失，缩略图淡入。
    case fluid
    /// 不缩放、不抬起、短横印与选中态即时切换，出现 / 消失只做短暂淡入淡出。
    case reduced
}

public struct PanelAppearance: Equatable, Sendable {
    public let surface: PanelSurface
    /// 选中卡片外包一圈玻璃光晕（类似系统 ⌘Tab）：缩略图不再抬起放大，也不画朱砂描边。
    public let selectionHalo: Bool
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
    /// 选中缩略图的描边宽度（pt）：宣纸为朱砂描边；玻璃光晕时缩略图只用发丝描边。
    public let selectedStrokeWidth: Double
    /// 未选中缩略图的发丝描边宽度（pt）。
    public let unselectedStrokeWidth: Double

    public init(
        surface: PanelSurface,
        selectionHalo: Bool,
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
        self.surface = surface
        self.selectionHalo = selectionHalo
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
    public static let raisedScale = 1.02
    public static let liftDistance = 5.0
    public static let selectedStroke = 2.0
    public static let boldSelectedStroke = 2.4
    public static let hairlineStroke = 1.0
    public static let boldHairlineStroke = 1.5

    public static func resolve(
        style: PanelStyle, reduceTransparency: Bool, increaseContrast: Bool, reduceMotion: Bool
    ) -> PanelAppearance {
        let fluid = !reduceMotion
        let keepsOpaque = reduceTransparency || increaseContrast
        let surface = surface(for: style)
        let halo = surface == .glass
        let raises = fluid && !halo
        return PanelAppearance(
            surface: surface,
            selectionHalo: halo,
            increasedContrast: increaseContrast,
            prefersSolidFills: keepsOpaque,
            motion: fluid ? .fluid : .reduced,
            unselectedOpacity: keepsOpaque ? 1 : fadedOpacity,
            unselectedSaturation: keepsOpaque ? mutedSaturation : 1,
            unselectedScale: fluid ? shrunkScale : 1,
            selectedScale: raises ? raisedScale : 1,
            selectedLift: raises ? liftDistance : 0,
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

    private static func surface(for style: PanelStyle) -> PanelSurface {
        switch style {
        case .liquidGlass: return .glass
        case .paper: return .paper
        }
    }
}
