import SwiftUI

/// 主窗口「宣纸与朱砂」的色值。只用在主窗口（右侧面板与侧栏），切换面板仍是液态玻璃「凝露」，不读这里。
///
/// - 面板：宣纸底 #F7F2E8 系三色渐变，深色为松烟墨；上面叠一层很淡的径向 App 主色（`AppTint.paperWash`）。
/// - 卡片：暖白 rgba(255,253,249,.86)，圆角 16，0.75pt 暖色细线。
/// - 文字三级：#181A1D / 68% / 46%。
/// - 朱砂 `Theme.cinnabar` 是唯一的强调色：侧栏选中竖条、选中图标、开关打开时的底色、红点。
extension Theme {
    /// 面板底色的三个色停（左上到右下）。
    static func paperStops(dark: Bool) -> [Color] {
        dark
            ? [RGB(r: 0.125, g: 0.122, b: 0.133).color, RGB(r: 0.110, g: 0.110, b: 0.122).color, RGB(r: 0.098, g: 0.098, b: 0.110).color]
            : [RGB(r: 0.984, g: 0.969, b: 0.941).color, RGB(r: 0.969, g: 0.949, b: 0.910).color, RGB(r: 0.953, g: 0.925, b: 0.878).color]
    }

    /// 墨色文字（浅色模式）#181A1D。
    static let paperInk = RGB(r: 0.094, g: 0.102, b: 0.114)
    /// 次级、三级文字的底色 rgb(28,30,36)，分别取 68% 与 46%。
    static let paperInkSoft = RGB(r: 0.110, g: 0.118, b: 0.141)
    /// 暖色细线 rgb(38,30,22)。
    static let paperHairline = RGB(r: 0.149, g: 0.118, b: 0.086)
    /// 卡片暖白 rgb(255,253,249)。
    static let paperCard = RGB(r: 1.0, g: 0.992, b: 0.976)
    /// 卡片里分组的底（① 每对 App）rgb(244,238,227)。
    static let paperRecessed = RGB(r: 0.957, g: 0.933, b: 0.890)
    /// 侧栏选中胶囊、底部状态卡的暖白玻璃 rgb(255,253,248)。
    static let paperGlass = RGB(r: 1.0, g: 0.992, b: 0.973)
    /// 深色模式的卡片：比松烟墨底略亮。
    static let inkCard = RGB(r: 0.150, g: 0.148, b: 0.160)
}

extension View {
    /// 主窗口里的开关：朱砂底色（系统 `Toggle`，不自己画）。
    func paperSwitch() -> some View {
        labelsHidden().toggleStyle(.switch).tint(Theme.cinnabar)
    }
}
