/// 方案 C「画卷朱批」的面板尺寸单一来源。
///
/// App 侧 `SwitcherMetrics` 的卡片 / 聚焦栏 / 提示条尺寸全部从这里读，
/// `PanelGeometry` 的窗口尺寸也从这里取 `metrics`，保证视图与窗口计算严格对齐，并能单测。
public enum PanelDimensions {
    // MARK: 卡片：大缩略图 + 单行标题 + 朱砂短横印

    public static let cardWidth = 216.0
    public static let thumbHeight = 138.0
    /// 缩略图与标题的间距。
    public static let titleGap = 8.0
    /// 单行 12pt 标题的行高。
    public static let titleHeight = 18.0
    /// 标题与朱砂短横印的间距。
    public static let sealGap = 4.0
    /// 朱砂短横印所在的槽高（印本身 3pt 高，垂直居中）。
    public static let sealHeight = 6.0
    /// 底部余量。
    public static let cardSlack = 4.0

    /// 138 + 8 + 18 + 4 + 6 + 4 = 178。
    public static var cardHeight: Double {
        thumbHeight + titleGap + titleHeight + sealGap + sealHeight + cardSlack
    }

    // MARK: 网格

    public static let cardSpacing = 18.0
    public static let rowSpacing = 18.0
    public static let maxColumns = 5
    public static let panelPadding = 26.0
    /// 网格上下预留的余量：选中卡片抬起、1.02 放大、朱砂描边与阴影不被滚动区域裁掉。
    public static let gridVerticalInset = 10.0

    // MARK: 网格之外的固定高度（顶部朱批聚焦栏 + 底部键帽提示条）

    public static let topPadding = 18.0
    /// 30pt 应用图标 + 两行文字（13.5pt 标题 / 11pt 说明）。
    public static let spotlightHeight = 44.0
    /// 聚焦栏与网格之间（中间一道细墨线）。
    public static let spotlightSpacing = 12.0
    public static let hintSpacing = 10.0
    public static let hintHeight = 26.0
    public static let bottomPadding = 16.0

    public static var topChrome: Double { topPadding + spotlightHeight + spotlightSpacing }
    public static var bottomChrome: Double { hintSpacing + hintHeight + bottomPadding }
    public static var chromeHeight: Double { topChrome + bottomChrome }

    // MARK: 窗口

    /// 窗口四周的透明边：玻璃高光、描边阴影和抬起动画不被窗口边界裁掉。
    public static let windowMargin = 24.0
    /// 有卡片时内容区最小宽度：单张卡片时朱批聚焦栏仍放得下完整标题与序号牌。
    public static let minContentWidth = 420.0
    public static let emptyWidth = 380.0
    public static let emptyHeight = 160.0

    public static var metrics: PanelGeometry.Metrics {
        PanelGeometry.Metrics(
            cardWidth: cardWidth,
            cardHeight: cardHeight,
            cardSpacing: cardSpacing,
            rowSpacing: rowSpacing,
            maxColumns: maxColumns,
            panelPadding: panelPadding,
            gridVerticalInset: gridVerticalInset,
            chromeHeight: chromeHeight,
            margin: windowMargin,
            minContentWidth: minContentWidth,
            emptyWidth: emptyWidth,
            emptyHeight: emptyHeight
        )
    }
}
