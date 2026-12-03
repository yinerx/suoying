import SwiftUI
import SwitcherCore

/// 视图尺寸。会影响窗口大小的尺寸全部来自 `PanelDimensions`（SwitcherCore，有单测），
/// 这里只做 CGFloat 转换，另加几项只在视图内部使用的细节尺寸。
enum SwitcherMetrics {
    // MARK: 卡片
    static let cardWidth = CGFloat(PanelDimensions.cardWidth)
    static let thumbHeight = CGFloat(PanelDimensions.thumbHeight)
    static let titleGap = CGFloat(PanelDimensions.titleGap)
    static let titleHeight = CGFloat(PanelDimensions.titleHeight)
    static let sealGap = CGFloat(PanelDimensions.sealGap)
    static let sealHeight = CGFloat(PanelDimensions.sealHeight)
    static let cardHeight = CGFloat(PanelDimensions.cardHeight)

    // MARK: 网格
    static let spacing = CGFloat(PanelDimensions.cardSpacing)
    static let rowSpacing = CGFloat(PanelDimensions.rowSpacing)
    static let panelPadding = CGFloat(PanelDimensions.panelPadding)
    static let gridVerticalInset = CGFloat(PanelDimensions.gridVerticalInset)

    // MARK: 聚焦栏与提示条
    static let topPadding = CGFloat(PanelDimensions.topPadding)
    static let bottomPadding = CGFloat(PanelDimensions.bottomPadding)
    static let spotlightHeight = CGFloat(PanelDimensions.spotlightHeight)
    static let spotlightSpacing = CGFloat(PanelDimensions.spotlightSpacing)
    static let hintSpacing = CGFloat(PanelDimensions.hintSpacing)
    static let hintHeight = CGFloat(PanelDimensions.hintHeight)
    static let windowMargin = CGFloat(PanelDimensions.windowMargin)

    // MARK: 只在视图内部使用
    /// 朱批聚焦栏左侧应用图标。
    static let spotlightIconSize: CGFloat = 30
    /// 缩略图内左下角的应用图标角标。
    static let cornerIconSize: CGFloat = 22
    static let cornerIconPadding: CGFloat = 2.5
    static let cornerIconRadius: CGFloat = 7
    static let thumbBadgeInset: CGFloat = 8
    /// 无缩略图（未授权屏幕录制 / 尚未抓到）时居中显示的大图标。
    static let placeholderIconSize: CGFloat = 60
    /// 朱砂短横印。
    static let sealWidth: CGFloat = 28
    static let sealThickness: CGFloat = 3
    static let scrollFadeLength = CGFloat(ScrollEdgeFade.defaultLength)

    static var geometry: PanelGeometry.Metrics { PanelDimensions.metrics }
}

extension PanelMotion {
    /// 玻璃托盘出现 / 消失：平常 materialize（逐渐调制折光），减少动态效果时不做玻璃过渡。
    var glassTransition: GlassEffectTransition {
        self == .fluid ? .materialize : .identity
    }

    /// 时长不超过 `SwitcherPanel.dismissDelay`，窗口收起前动画已经结束。
    var presentationAnimation: Animation {
        self == .fluid ? .easeInOut(duration: 0.18) : .easeOut(duration: 0.12)
    }

    /// 选中项变化：卡片抬起与朱砂短横印弹性伸缩；减少动态效果时即时切换。
    var selectionAnimation: Animation? {
        self == .fluid ? .spring(response: 0.32, dampingFraction: 0.78) : nil
    }

    /// 异步缩略图替换默认大图标时的轻柔淡入；减少动态效果时直接替换。
    var thumbnailAnimation: Animation? {
        self == .fluid ? .easeOut(duration: 0.15) : nil
    }

    /// 滚动跟随选中行。
    var scrollAnimation: Animation? {
        self == .fluid ? .easeOut(duration: 0.14) : nil
    }
}
