import AppKit
import SwiftUI
import SwitcherCore

/// 「宣纸与朱砂」配色：暖白纸面 / 松烟墨面 + 一点朱砂红作为唯一强调色。
/// 方案 C「画卷朱批」的液态玻璃托盘随系统外观自适应：浅色为清透素绢暖白玻，深色为中性松烟墨玻。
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

    /// 液态玻璃托盘染色 · 浅色「清透素绢暖白玻」。
    static let silkGlassTint = Color(red: 0.97, green: 0.96, blue: 0.93).opacity(0.68)
    /// 液态玻璃托盘染色 · 深色「中性松烟墨玻」（无偏冷蓝通道）。
    static let inkGlassTint = Color(red: 0.11, green: 0.10, blue: 0.11).opacity(0.62)

    /// 松烟墨字色。
    static let inkPrimary = Color(red: 0.09, green: 0.10, blue: 0.11)
    static let inkSecondary = Color(red: 0.14, green: 0.15, blue: 0.18).opacity(0.64)

    static let hairline = Color.primary.opacity(0.12)
    /// 「增强对比度」时用的描边。
    static let strongHairline = Color.primary.opacity(0.45)

    static let panelCorner: CGFloat = 22
    static let glassPanelCorner: CGFloat = 30
    static let thumbCorner: CGFloat = 12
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

    /// 玻璃托盘的定向高光边：浅色明亮，深色柔和。
    var rimColors: [Color] {
        let strong = increasedContrast
        if isDark {
            return [.white.opacity(strong ? 0.62 : 0.32), .white.opacity(strong ? 0.26 : 0.08), .white.opacity(strong ? 0.48 : 0.20)]
        }
        return [.white.opacity(0.92), .white.opacity(strong ? 0.50 : 0.28), .white.opacity(strong ? 0.80 : 0.62)]
    }

    var rimWidth: CGFloat { increasedContrast ? 1.5 : 0.9 }

    /// 聚焦栏下方的细墨线。
    var rule: Color { (isDark ? Color.white : Theme.inkPrimary).opacity(increasedContrast ? 0.36 : 0.14) }

    // MARK: 缩略图

    var thumbWell: Color { isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.05) }

    var thumbHairline: Color {
        guard isGlass else { return increasedContrast ? Theme.strongHairline : Theme.hairline }
        if isDark { return .white.opacity(increasedContrast ? 0.60 : 0.16) }
        return .black.opacity(increasedContrast ? 0.40 : 0.10)
    }

    var selectedThumbShadow: Color { Theme.cinnabar.opacity(isGlass ? 0.30 : 0.20) }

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
