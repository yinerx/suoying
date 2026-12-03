/// 切换面板的网格布局与窗口尺寸计算。
///
/// 窗口 = 内容区 + 四周一圈透明边：透明边留给液态玻璃的边缘高光、阴影、融合形变和抬起动画，
/// 不让窗口边界把它们裁掉。卡片超过单行上限时自动换行，末行相对面板内容区水平居中；
/// 高度超过屏幕可用高度时夹住面板高度，由网格区域内部纵向滚动。
public enum PanelGeometry {
    public struct Metrics: Equatable, Sendable {
        public let cardWidth: Double
        public let cardHeight: Double
        public let cardSpacing: Double
        public let rowSpacing: Double
        public let maxColumns: Int
        public let panelPadding: Double
        /// 卡片网格区域内部上下预留的余量：选中卡片抬起、阴影与融滴高光不被滚动区域裁掉。
        public let gridVerticalInset: Double
        /// 卡片网格之外的固定高度（面板上下内边距、顶部聚焦胶囊、底部提示条及间距）。
        public let chromeHeight: Double
        /// 窗口四周的透明边。
        public let margin: Double
        /// 有卡片时内容区的最小宽度，保证少量窗口时顶部聚焦胶囊和底部提示条不被压窄。
        public let minContentWidth: Double
        public let emptyWidth: Double
        public let emptyHeight: Double
        /// 内容区与屏幕可见区左右两侧至少留出的总宽度。
        public let screenInset: Double
        /// 内容区与屏幕可见区上下两侧至少留出的总高度。
        public let verticalScreenInset: Double

        public init(
            cardWidth: Double,
            cardHeight: Double,
            cardSpacing: Double,
            rowSpacing: Double? = nil,
            maxColumns: Int = 5,
            panelPadding: Double,
            gridVerticalInset: Double = 0,
            chromeHeight: Double,
            margin: Double,
            minContentWidth: Double = 380,
            emptyWidth: Double = 380,
            emptyHeight: Double = 160,
            screenInset: Double = 80,
            verticalScreenInset: Double = 80
        ) {
            self.cardWidth = cardWidth
            self.cardHeight = cardHeight
            self.cardSpacing = cardSpacing
            self.rowSpacing = rowSpacing ?? cardSpacing
            self.maxColumns = maxColumns
            self.panelPadding = panelPadding
            self.gridVerticalInset = gridVerticalInset
            self.chromeHeight = chromeHeight
            self.margin = margin
            self.minContentWidth = minContentWidth
            self.emptyWidth = emptyWidth
            self.emptyHeight = emptyHeight
            self.screenInset = screenInset
            self.verticalScreenInset = verticalScreenInset
        }
    }

    public struct Size: Equatable, Sendable {
        public let width: Double
        public let height: Double

        public init(width: Double, height: Double) {
            self.width = width
            self.height = height
        }
    }

    /// 单行布局信息：该行对应的元素区间，以及相对内容区左边缘居中后的起点偏移。
    public struct Row: Equatable, Sendable {
        public let index: Int
        public let range: Range<Int>
        public let leadingOffset: Double

        public init(index: Int, range: Range<Int>, leadingOffset: Double) {
            self.index = index
            self.range = range
            self.leadingOffset = leadingOffset
        }

        public var count: Int { range.count }
    }

    /// 完整布局结果：行列拆法、每行居中偏移、内容与窗口尺寸、是否需要纵向滚动。
    public struct Layout: Equatable, Sendable {
        public let columns: Int
        public let rows: [Row]
        public let contentSize: Size
        public let windowSize: Size
        public let gridViewportHeight: Double
        public let gridContentHeight: Double
        public let scrollsVertically: Bool

        public init(
            columns: Int,
            rows: [Row],
            contentSize: Size,
            windowSize: Size,
            gridViewportHeight: Double,
            gridContentHeight: Double,
            scrollsVertically: Bool
        ) {
            self.columns = columns
            self.rows = rows
            self.contentSize = contentSize
            self.windowSize = windowSize
            self.gridViewportHeight = gridViewportHeight
            self.gridContentHeight = gridContentHeight
            self.scrollsVertically = scrollsVertically
        }

        public var rowCount: Int { rows.count }
    }

    /// 在给定可用屏幕宽高下，计算面板的多行换行布局与窗口总尺寸。
    public static func layout(
        itemCount: Int,
        availableWidth: Double,
        availableHeight: Double,
        metrics: Metrics
    ) -> Layout {
        let maxWidth = max(availableWidth - metrics.screenInset, 0)
        let maxHeight = max(availableHeight - metrics.verticalScreenInset, 0)
        guard itemCount > 0 else {
            return emptyLayout(maxWidth: maxWidth, maxHeight: maxHeight, metrics: metrics)
        }

        let fitting = maxFittingColumns(availableWidth: availableWidth, metrics: metrics)
        let columns = min(itemCount, fitting)
        let widestRow = rowWidth(cardCount: columns, metrics: metrics)
        let paddedWidth = widestRow + metrics.panelPadding * 2
        let naturalWidth = max(paddedWidth, metrics.minContentWidth)
        let contentWidth = min(naturalWidth, maxWidth)

        let rows = buildRows(
            itemCount: itemCount, columns: columns, contentWidth: contentWidth, metrics: metrics
        )
        let gridContentHeight = totalGridHeight(rowCount: rows.count, metrics: metrics)
        let naturalHeight = gridContentHeight + metrics.chromeHeight
        let contentHeight = min(naturalHeight, maxHeight)
        let gridViewportHeight = max(contentHeight - metrics.chromeHeight, 0)

        let contentSize = Size(width: contentWidth, height: contentHeight)
        let windowSize = Size(
            width: contentWidth + metrics.margin * 2,
            height: contentHeight + metrics.margin * 2
        )
        return Layout(
            columns: columns,
            rows: rows,
            contentSize: contentSize,
            windowSize: windowSize,
            gridViewportHeight: gridViewportHeight,
            gridContentHeight: gridContentHeight,
            scrollsVertically: naturalHeight > maxHeight
        )
    }

    /// 在屏幕可用宽度内单行最多能容纳的列数，上限为 `metrics.maxColumns`，至少 1 列。
    public static func maxFittingColumns(availableWidth: Double, metrics: Metrics) -> Int {
        let limit = max(metrics.maxColumns, 1)
        let maxWidth = max(availableWidth - metrics.screenInset, 0)
        let innerWidth = maxWidth - metrics.panelPadding * 2
        guard innerWidth >= metrics.cardWidth, metrics.cardWidth > 0 else { return 1 }
        let step = metrics.cardWidth + metrics.cardSpacing
        guard step > 0 else { return 1 }
        let fitting = Int((innerWidth + metrics.cardSpacing) / step)
        return min(limit, max(fitting, 1))
    }

    /// 指定卡片总数与列数时，某一张卡片所在的行号。
    public static func rowIndex(for itemIndex: Int, columns: Int) -> Int? {
        guard itemIndex >= 0, columns > 0 else { return nil }
        return itemIndex / columns
    }

    /// 一行里排 `cardCount` 张卡片所需的净宽度（不含面板左右内边距）。
    public static func rowWidth(cardCount: Int, metrics: Metrics) -> Double {
        guard cardCount > 0 else { return 0 }
        let cards = Double(cardCount) * metrics.cardWidth
        let gaps = Double(cardCount - 1) * metrics.cardSpacing
        return cards + gaps
    }

    private static func totalGridHeight(rowCount: Int, metrics: Metrics) -> Double {
        guard rowCount > 0 else { return 0 }
        let cards = Double(rowCount) * metrics.cardHeight
        let gaps = Double(rowCount - 1) * metrics.rowSpacing
        let insets = metrics.gridVerticalInset * 2
        return cards + gaps + insets
    }

    private static func buildRows(
        itemCount: Int, columns: Int, contentWidth: Double, metrics: Metrics
    ) -> [Row] {
        guard itemCount > 0, columns > 0 else { return [] }
        var rows: [Row] = []
        var start = 0
        var rowIndex = 0
        while start < itemCount {
            let end = min(start + columns, itemCount)
            let width = rowWidth(cardCount: end - start, metrics: metrics)
            let leadingOffset = max((contentWidth - width) / 2, 0)
            rows.append(Row(index: rowIndex, range: start..<end, leadingOffset: leadingOffset))
            start = end
            rowIndex += 1
        }
        return rows
    }

    private static func emptyLayout(
        maxWidth: Double, maxHeight: Double, metrics: Metrics
    ) -> Layout {
        let contentWidth = min(metrics.emptyWidth, maxWidth)
        let contentHeight = min(metrics.emptyHeight, maxHeight)
        let contentSize = Size(width: contentWidth, height: contentHeight)
        let windowSize = Size(
            width: contentWidth + metrics.margin * 2,
            height: contentHeight + metrics.margin * 2
        )
        return Layout(
            columns: 0,
            rows: [],
            contentSize: contentSize,
            windowSize: windowSize,
            gridViewportHeight: 0,
            gridContentHeight: 0,
            scrollsVertically: false
        )
    }
}
