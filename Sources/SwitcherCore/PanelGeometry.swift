/// 切换面板窗口尺寸。窗口 = 内容区 + 四周一圈透明边：
/// 透明边留给玻璃的边缘高光、融合形变和弹性动画，不让窗口边界把它们裁掉。
public enum PanelGeometry {
    public struct Metrics: Equatable, Sendable {
        public let cardWidth: Double
        public let cardHeight: Double
        public let cardSpacing: Double
        public let panelPadding: Double
        /// 卡片之外的固定高度（上下内边距、提示条等）。
        public let chromeHeight: Double
        /// 窗口四周的透明边。
        public let margin: Double
        public let emptyWidth: Double
        public let emptyHeight: Double
        /// 内容区与屏幕可见区左右两侧至少留出的总宽度。
        public let screenInset: Double

        public init(
            cardWidth: Double, cardHeight: Double, cardSpacing: Double,
            panelPadding: Double, chromeHeight: Double, margin: Double,
            emptyWidth: Double = 380, emptyHeight: Double = 160, screenInset: Double = 80
        ) {
            self.cardWidth = cardWidth
            self.cardHeight = cardHeight
            self.cardSpacing = cardSpacing
            self.panelPadding = panelPadding
            self.chromeHeight = chromeHeight
            self.margin = margin
            self.emptyWidth = emptyWidth
            self.emptyHeight = emptyHeight
            self.screenInset = screenInset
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

    /// 窗口总尺寸（含透明边）。内容区宽度不超过 `availableWidth - screenInset`，超出部分靠横向滚动。
    public static func windowSize(itemCount: Int, availableWidth: Double, metrics: Metrics) -> Size {
        let content = contentSize(itemCount: itemCount, metrics: metrics)
        let width = min(content.width, max(availableWidth - metrics.screenInset, 0))
        return Size(width: width + metrics.margin * 2, height: content.height + metrics.margin * 2)
    }

    /// 内容区尺寸（不含透明边）。
    public static func contentSize(itemCount: Int, metrics: Metrics) -> Size {
        guard itemCount > 0 else { return Size(width: metrics.emptyWidth, height: metrics.emptyHeight) }
        let cards = Double(itemCount)
        let strip = cards * metrics.cardWidth + (cards - 1) * metrics.cardSpacing
        return Size(
            width: strip + metrics.panelPadding * 2,
            height: metrics.cardHeight + metrics.chromeHeight
        )
    }
}
