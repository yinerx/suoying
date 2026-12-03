import AppKit
import SwiftUI

/// 「宣纸与朱砂」配色：暖白纸面 / 松烟墨面 + 一点朱砂红作为唯一强调色，
/// 液态玻璃模式使用「浮光叠檐」中性暮色石英调大托盘与浅暖白选中融滴。
enum Theme {
    static let cinnabar = Color(red: 0.80, green: 0.25, blue: 0.18)
    /// 暮色玻璃上的亮朱砂强调：用于选中卡片光边与顶部聚焦红点。
    static let cinnabarHighlight = Color(red: 0.90, green: 0.35, blue: 0.27)
    static let jade = Color(red: 0.24, green: 0.55, blue: 0.45)

    /// 浅色：米白；深色：松烟墨。
    static let paper = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1)
            : NSColor(red: 0.97, green: 0.95, blue: 0.91, alpha: 1)
    })

    /// 浮光叠檐底层玻璃托盘的中性暮色石英染色（压住花哨壁纸噪点，保持透光，不偏蓝）。
    static let twilightCanopyTint = Color(red: 0.16, green: 0.19, blue: 0.25).opacity(0.46)
    /// 暮色大托盘内未选中名签、顶部聚焦胶囊与底部提示条的轻度浮玻染色。
    static let eavesPillTint = Color.white.opacity(0.10)
    /// 选中项名签与融滴朱砂印共用的浅暖白玻璃染色。
    static let eavesSelectedTint = Color(red: 0.99, green: 0.98, blue: 0.96).opacity(0.88)

    static let eavesPrimaryText = Color.white.opacity(0.94)
    static let eavesSecondaryText = Color.white.opacity(0.68)
    static let eavesHintText = Color.white.opacity(0.84)
    static let eavesBorder = Color.white.opacity(0.24)
    static let eavesStrongBorder = Color.white.opacity(0.72)

    /// 亮色选中名签胶囊里的松烟墨字色。
    static let inkPrimary = Color(red: 0.09, green: 0.10, blue: 0.11)
    static let inkSecondary = Color(red: 0.14, green: 0.15, blue: 0.18).opacity(0.64)

    static let hairline = Color.primary.opacity(0.12)
    /// 「增强对比度」时用的描边。
    static let strongHairline = Color.primary.opacity(0.45)

    static let panelCorner: CGFloat = 22
    static let glassPanelCorner: CGFloat = 34
    static let thumbCorner: CGFloat = 12
}
