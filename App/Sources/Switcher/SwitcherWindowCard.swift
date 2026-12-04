import AppKit
import SwiftUI
import SwitcherCore

/// 大缩略图极简卡片：缩略图 138pt 高 + 单行窗口标题 + 底部朱砂短横印。
/// 应用名不在卡片上重复：由缩略图内左下角的图标角标与顶部朱批聚焦栏呈现。
struct WindowCard: View {
    let item: SwitcherViewModel.Item
    let thumbnail: NSImage?
    let isSelected: Bool
    let appearance: PanelAppearance
    let palette: InkPalette
    let onHover: () -> Void
    let onClick: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            CardThumbnail(
                item: item,
                thumbnail: thumbnail,
                isSelected: isSelected,
                appearance: appearance,
                palette: palette
            )
            title
                .padding(.top, SwitcherMetrics.titleGap)
            CinnabarSeal(isSelected: isSelected)
                .padding(.top, SwitcherMetrics.sealGap)
        }
        .frame(width: SwitcherMetrics.cardWidth, height: SwitcherMetrics.cardHeight, alignment: .top)
        .contentShape(Rectangle())
        .onTapGesture(perform: onClick)
        .onContinuousHover { phase in
            // 防误触（指针没真正移动就不采纳）在 SwitcherController 里把关。
            if case .active = phase { onHover() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(accessibilityTraits)
        .accessibilityAction(.default, onClick)
    }

    private var title: some View {
        Text(item.title)
            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? palette.selectedTitle : palette.unselectedTitle)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 4)
            .frame(width: SwitcherMetrics.cardWidth, height: SwitcherMetrics.titleHeight)
    }

    private var accessibilityText: String {
        let parts = [item.title, item.appName, item.isMinimized ? L10n.switcherMinimized : nil]
        return parts.compactMap { $0 }.joined(separator: ", ")
    }

    private var accessibilityTraits: AccessibilityTraits {
        isSelected ? [.isButton, .isSelected] : [.isButton]
    }
}

/// 卡片底部的朱砂短横印：选中 28×3pt，未选中宽度为 0 且透明。
/// 弹性伸缩来自 SwitcherView 上的选中动画；减少动态效果时动画为 nil，即时切换。
struct CinnabarSeal: View {
    let isSelected: Bool

    var body: some View {
        Capsule()
            .fill(Theme.cinnabar)
            .frame(width: isSelected ? SwitcherMetrics.sealWidth : 0, height: SwitcherMetrics.sealThickness)
            .opacity(isSelected ? 1 : 0)
            .frame(height: SwitcherMetrics.sealHeight)
            .accessibilityHidden(true)
    }
}

/// 缩略图：内容层，不上玻璃。宣纸风格选中时抬起、放大 1.02、朱砂描边 + 柔和朱砂阴影；
/// 玻璃风格的选中项由卡片外的玻璃光晕标出，缩略图保持发丝描边与常规投影。
struct CardThumbnail: View {
    let item: SwitcherViewModel.Item
    let thumbnail: NSImage?
    let isSelected: Bool
    let appearance: PanelAppearance
    let palette: InkPalette

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.thumbCorner, style: .continuous)
    }

    var body: some View {
        shape.fill(palette.thumbWell)
            .overlay(artwork)
            .overlay(alignment: .topTrailing) {
                if item.isMinimized {
                    MinimizedBadge(solid: appearance.prefersSolidFills)
                        .padding(7)
                }
            }
            .overlay(shape.strokeBorder(strokeColor, lineWidth: strokeWidth))
            .frame(width: SwitcherMetrics.cardWidth, height: SwitcherMetrics.thumbHeight)
            .opacity(isSelected ? 1 : appearance.unselectedOpacity)
            .shadow(color: shadow.color, radius: shadow.radius, y: shadow.y)
            .scaleEffect(scale)
            .offset(y: isSelected ? -CGFloat(appearance.selectedLift) : 0)
    }

    /// 画面与左下角图标一起降饱和（已收起 / 不允许变淡时的未选中项），描边与小标保持原色。
    private var artwork: some View {
        ZStack(alignment: .bottomLeading) {
            ThumbnailArtwork(
                thumbnail: thumbnail,
                icon: item.icon,
                animation: appearance.motion.thumbnailAnimation
            )
            .padding(3)
            if thumbnail != nil, let icon = item.icon {
                CornerAppIcon(icon: icon, solid: appearance.prefersSolidFills)
                    .padding(SwitcherMetrics.thumbBadgeInset)
            }
        }
        .saturation(appearance.thumbnailSaturation(isSelected: isSelected, isMinimized: item.isMinimized))
    }

    /// 选中且没有玻璃光晕代劳时，缩略图自己画朱砂描边与朱砂投影。
    private var marksSelection: Bool { isSelected && !appearance.selectionHalo }

    private var strokeColor: Color {
        marksSelection ? palette.accent : palette.thumbHairline
    }

    private var strokeWidth: CGFloat {
        CGFloat(marksSelection ? appearance.selectedStrokeWidth : appearance.unselectedStrokeWidth)
    }

    private var shadow: ThumbShadow {
        marksSelection ? ThumbShadow(color: palette.selectedThumbShadow, radius: 12, y: 4) : palette.unselectedThumbShadow
    }

    private var scale: CGFloat {
        CGFloat(isSelected ? appearance.selectedScale : appearance.unselectedScale)
    }
}

/// 缩略图画面或默认大图标。异步截图到达替换大图标时淡入（`animation` 为 nil 时即时替换）。
struct ThumbnailArtwork: View {
    let thumbnail: NSImage?
    let icon: NSImage?
    let animation: Animation?

    var body: some View {
        ZStack {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.thumbCorner - 2, style: .continuous))
                    .transition(.opacity)
            } else if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: SwitcherMetrics.placeholderIconSize, height: SwitcherMetrics.placeholderIconSize)
                    .opacity(0.88)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(animation, value: thumbnail != nil)
    }
}

/// 缩略图内左下角的应用图标角标：22pt 图标 + 轻圆角暗半透明衬底。
struct CornerAppIcon: View {
    let icon: NSImage
    let solid: Bool

    var body: some View {
        Image(nsImage: icon)
            .resizable()
            .interpolation(.high)
            .frame(width: SwitcherMetrics.cornerIconSize, height: SwitcherMetrics.cornerIconSize)
            .padding(SwitcherMetrics.cornerIconPadding)
            .background(
                RoundedRectangle(cornerRadius: SwitcherMetrics.cornerIconRadius, style: .continuous)
                    .fill(Color.black.opacity(solid ? 0.62 : 0.35))
            )
            .accessibilityHidden(true)
    }
}

/// 缩略图内右上角的「已收起」暗半透明胶囊微标。
struct MinimizedBadge: View {
    let solid: Bool

    var body: some View {
        Text(L10n.switcherMinimized)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(Color.white.opacity(0.94))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.black.opacity(solid ? 0.72 : 0.48)))
            .fixedSize()
            .accessibilityHidden(true)
    }
}
