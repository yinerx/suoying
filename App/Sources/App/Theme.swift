import AppKit
import SwiftUI
import SwitcherCore

/// 「宣纸与朱砂」配色：暖白纸面 / 松烟墨面 + 一点朱砂红作为唯一强调色。
/// 液态玻璃托盘「凝露」：染色压到很淡，让系统的边缘折射与镜面高光透出来；
/// 文字靠托盘内一块边缘羽化的「凝实芯」托住，浅色为素绢暖白，深色为中性松烟墨。
enum Theme {
    static let cinnabar = Color(red: 0.80, green: 0.25, blue: 0.18)
    /// 深色玻璃 / 墨面上的亮朱砂：选中描边、序号牌字色。
    static let cinnabarHighlight = Color(red: 0.93, green: 0.40, blue: 0.31)
    /// 浅色面上的深朱砂：选中标题、序号牌字色，保证白底上的对比度。
    static let cinnabarDeep = Color(red: 0.62, green: 0.15, blue: 0.10)
    /// 深色序号牌的朱砂暗底。
    static let cinnabarShade = Color(red: 0.36, green: 0.09, blue: 0.07)
    static let jade = Color(red: 0.24, green: 0.55, blue: 0.45)
    /// 权限「待授权」的柔和琥珀：与品牌朱砂区分开，不制造告警感。
    static let amber = Color(red: 0.74, green: 0.49, blue: 0.12)

    /// 浅色：米白；深色：松烟墨。
    static let paper = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1)
            : NSColor(red: 0.97, green: 0.95, blue: 0.91, alpha: 1)
    })

    /// 液态玻璃托盘染色 · 浅色：只留一丝暖白，不压住折光边。
    static let silkGlassTint = Color(red: 0.98, green: 0.97, blue: 0.94).opacity(0.10)
    /// 液态玻璃托盘染色 · 深色：一丝中性墨色（无偏冷蓝通道）。
    static let inkGlassTint = Color(red: 0.11, green: 0.10, blue: 0.11).opacity(0.18)

    /// 凝实芯 · 浅色素绢暖白。
    static let silkCore = Color(red: 0.98, green: 0.96, blue: 0.92)
    /// 凝实芯 · 深色中性松烟墨。
    static let inkCore = Color(red: 0.09, green: 0.09, blue: 0.10)

    /// 松烟墨字色。
    static let inkPrimary = Color(red: 0.09, green: 0.10, blue: 0.11)
    static let inkSecondary = Color(red: 0.14, green: 0.15, blue: 0.18).opacity(0.64)

    static let hairline = Color.primary.opacity(0.12)
    /// 「增强对比度」时用的描边。
    static let strongHairline = Color.primary.opacity(0.45)

    static let panelCorner: CGFloat = 22
    static let glassPanelCorner: CGFloat = 30
    static let thumbCorner: CGFloat = 12
    /// 选中光晕比卡片外扩的距离；不超过卡片间距与网格上下余量的一半，光晕不压到邻卡和滚动边缘。
    static let haloInset: CGFloat = 8
    /// 光晕圆角与缩略图圆角同心。
    static var haloCorner: CGFloat { thumbCorner + haloInset }
    /// 凝实芯离托盘边缘的距离与羽化半径：芯外这一圈留给系统的折光边。
    static let coreInset: CGFloat = 16
    static let coreFeather: CGFloat = 14
}

/// 切换面板的一套墨色：由「浅色 / 深色」与「增强对比度」决定，玻璃与宣纸共用同一套字色，
/// 只有托盘、缩略图投影等少数项区分两种面板风格。视图里只读这里，不散落颜色判断。
struct InkPalette {
    let surface: PanelSurface
    let isDark: Bool
    let increasedContrast: Bool

    init(surface: PanelSurface, colorScheme: ColorScheme, increasedContrast: Bool) {
        self.surface = surface
        self.isDark = colorScheme == .dark
        self.increasedContrast = increasedContrast
    }

    private var isGlass: Bool { surface == .glass }

    // MARK: 文字

    var primaryText: Color { isDark ? Color.white.opacity(0.94) : Theme.inkPrimary }

    var secondaryText: Color {
        if isDark { return Color.white.opacity(increasedContrast ? 0.82 : 0.64) }
        return increasedContrast ? Theme.inkPrimary.opacity(0.82) : Theme.inkSecondary
    }

    /// 未选中卡片标题：主字色降透明度。
    var unselectedTitle: Color { primaryText.opacity(increasedContrast ? 0.92 : 0.72) }

    /// 选中卡片标题：浅色深朱砂，深色纯白。
    var selectedTitle: Color { isDark ? .white : Theme.cinnabarDeep }

    /// 朱砂强调（选中描边、同应用模式说明、空状态竖线）。
    var accent: Color { isDark ? Theme.cinnabarHighlight : Theme.cinnabar }

    // MARK: 托盘与分隔

    var glassTint: Color { isDark ? Theme.inkGlassTint : Theme.silkGlassTint }

    /// 凝实芯：增强对比度时更实，保证字色对比。
    var coreFill: Color {
        let base = isDark ? Theme.inkCore : Theme.silkCore
        if increasedContrast { return base.opacity(isDark ? 0.78 : 0.72) }
        return base.opacity(isDark ? 0.55 : 0.50)
    }

    /// 只在「增强对比度」时给托盘与选中光晕补一道描边，平常让系统高光边自己呈现。
    var glassOutline: Color { (isDark ? Color.white : Theme.inkPrimary).opacity(isDark ? 0.55 : 0.40) }
    var glassOutlineWidth: CGFloat { 1.5 }

    /// 选中光晕的玻璃染色：比托盘略亮，像一滴凸起的水。
    var haloTint: Color { .white.opacity(isDark ? 0.10 : 0.28) }

    /// 聚焦栏下方的细墨线。
    var rule: Color { (isDark ? Color.white : Theme.inkPrimary).opacity(increasedContrast ? 0.36 : 0.14) }

    // MARK: 缩略图

    var thumbWell: Color { isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.05) }

    var thumbHairline: Color {
        guard isGlass else { return increasedContrast ? Theme.strongHairline : Theme.hairline }
        if isDark { return .white.opacity(increasedContrast ? 0.60 : 0.16) }
        return .black.opacity(increasedContrast ? 0.40 : 0.10)
    }

    /// 宣纸选中缩略图的朱砂投影；玻璃风格的选中项由光晕标出，缩略图沿用未选中投影。
    var selectedThumbShadow: Color { Theme.cinnabar.opacity(0.20) }

    /// 未选中缩略图投影：宣纸为极轻的纸面贴边投影，玻璃按明暗取不同深度。
    var unselectedThumbShadow: ThumbShadow {
        guard isGlass else { return ThumbShadow(color: .black.opacity(0.08), radius: 4, y: 1.5) }
        return ThumbShadow(color: .black.opacity(isDark ? 0.28 : 0.12), radius: 6, y: 3)
    }

    // MARK: 序号牌（朱砂印章）

    var sealFill: Color { isDark ? Theme.cinnabarShade.opacity(0.72) : Theme.cinnabar.opacity(0.10) }
    var sealStroke: Color { isDark ? Theme.cinnabarHighlight.opacity(0.80) : Theme.cinnabar.opacity(0.55) }
    var sealText: Color { isDark ? Theme.cinnabarHighlight : Theme.cinnabarDeep }

    // MARK: 键帽、胶囊小标、空状态卡

    var keycapFill: Color { isDark ? Color.white.opacity(0.10) : Color.white.opacity(0.70) }
    var keycapStroke: Color { (isDark ? Color.white : Theme.inkPrimary).opacity(increasedContrast ? 0.45 : 0.16) }
    var keycapText: Color { primaryText.opacity(0.9) }

    var tagFill: Color { (isDark ? Color.white : Theme.inkPrimary).opacity(0.08) }
    var tagStroke: Color { (isDark ? Color.white : Theme.inkPrimary).opacity(increasedContrast ? 0.40 : 0.14) }

    var emptyCardFill: Color { isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.035) }
}

struct ThumbShadow {
    let color: Color
    let radius: CGFloat
    let y: CGFloat
}
