import SwiftUI
import SwitcherCore

/// 横向缩略图条。
///
/// 液态玻璃风格：窗口完全透明、没有整块背景。玻璃只给三类浮在上层的小元素——
/// 每张卡片的名签（标题 + App 名）、跟着选中项走的「印」、底部提示条——
/// 内容直接放在玻璃上，全部在同一个 `GlassEffectContainer` 里。缩略图是内容层，不上玻璃。
/// 不加染色、描边和自画阴影，边缘折光和高光交给系统。
///
/// 宣纸风格：不透明纸色整块底子（不用材质模糊），选中项是朱砂标题 + 朱砂短线。
struct SwitcherView: View {
    @ObservedObject var model: SwitcherViewModel
    @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency
    @Environment(\.colorSchemeContrast) private var envContrast
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion
    @Namespace private var glassNamespace

    /// SwiftUI 环境值与 NSWorkspace 读数任一为真就算开启。
    private var appearance: PanelAppearance {
        PanelAppearance.resolve(
            style: model.panelStyle,
            reduceTransparency: envReduceTransparency || model.reduceTransparency,
            increaseContrast: envContrast == .increased || model.increaseContrast,
            reduceMotion: envReduceMotion || model.reduceMotion
        )
    }

    var body: some View {
        surface
            // 窗口四周的透明边：玻璃高光、融合形变和弹性动画不会被窗口边界裁掉。
            .padding(SwitcherMetrics.windowMargin)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(appearance.motion.presentationAnimation, value: model.isPresented)
            .animation(appearance.motion.selectionAnimation, value: model.selection)
    }

    @ViewBuilder
    private var surface: some View {
        switch appearance.surface {
        case .glass:
            // 容器常驻，里面的玻璃随 isPresented 插入 / 移除，才能走 glassEffectTransition。
            GlassEffectContainer(spacing: SwitcherMetrics.glassMergeSpacing) {
                ZStack {
                    if model.isPresented { stack }
                }
            }
        case .paper:
            ZStack {
                if model.isPresented {
                    stack.background(PaperBackground(increasedContrast: appearance.increasedContrast))
                }
            }
        }
    }

    private var stack: some View {
        VStack(spacing: SwitcherMetrics.hintSpacing) {
            if model.items.isEmpty {
                emptyState
            } else {
                strip
            }
            hint
        }
        .padding(.vertical, SwitcherMetrics.verticalPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var strip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: SwitcherMetrics.spacing) {
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                        WindowCard(
                            item: item,
                            thumbnail: item.windowID.flatMap { model.thumbnails[$0] },
                            isSelected: index == model.selection,
                            appearance: appearance,
                            namespace: glassNamespace
                        )
                        .id(item.id)
                    }
                }
                // 左右内边距放在滚动内容里，滚到两端时名签玻璃也有余量。
                .padding(.horizontal, SwitcherMetrics.panelPadding)
                .padding(.vertical, SwitcherMetrics.stripVerticalInset)
            }
            .onChange(of: model.selection) { _, newValue in
                scroll(proxy, to: newValue)
            }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, to index: Int?) {
        guard let index, model.items.indices.contains(index) else { return }
        let target = model.items[index].id
        guard appearance.motion == .fluid else {
            proxy.scrollTo(target, anchor: .center)
            return
        }
        withAnimation(.easeOut(duration: 0.12)) {
            proxy.scrollTo(target, anchor: .center)
        }
    }

    private var hint: some View {
        Text(L10n.switcherHint)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .modifier(chip(.hint))
    }

    private var emptyState: some View {
        Label(L10n.switcherEmpty, systemImage: "rectangle.dashed")
            .font(.system(size: 14, weight: .medium, design: .serif))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .modifier(chip(.empty))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func chip(_ id: GlassID) -> GlassChip {
        GlassChip(
            enabled: appearance.surface == .glass, id: id,
            namespace: glassNamespace, transition: appearance.motion.glassTransition
        )
    }
}

/// glassEffectID 用的标识。同一个命名空间里只用这一种类型。
enum GlassID: Hashable, Sendable {
    case caption(WindowIdentity)
    /// 选中标记「印」：所有卡片共用这一个 ID，选中项变化时在卡片之间流动。
    case seal
    case hint
    case empty
}

/// 把内容本身放到 `.regular` 玻璃上（不是垫一层空玻璃）。宣纸风格下原样返回内容。
/// 不染色、不描边、不加阴影。
private struct GlassChip: ViewModifier {
    let enabled: Bool
    let id: GlassID
    let namespace: Namespace.ID
    let transition: GlassEffectTransition

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .glassEffect(.regular, in: Capsule())
                .glassEffectID(id, in: namespace)
                .glassEffectTransition(transition)
        } else {
            content
        }
    }
}

extension PanelMotion {
    /// 出现 / 消失：平常 materialize（逐渐调制折光），减少动态效果时不做玻璃过渡。
    var glassTransition: GlassEffectTransition {
        self == .fluid ? .materialize : .identity
    }

    /// 时长不超过 `SwitcherPanel.dismissDelay`，窗口收起前动画已经结束。
    var presentationAnimation: Animation {
        self == .fluid ? .easeInOut(duration: 0.18) : .easeOut(duration: 0.12)
    }

    /// 选中项变化：弹性动画让「印」在名签之间流动、融合；减少动态效果时直接跳过去。
    var selectionAnimation: Animation? {
        self == .fluid ? .spring(response: 0.34, dampingFraction: 0.7) : nil
    }
}

/// 宣纸风格的整块底子：不透明纸色。不是玻璃，所以可以有描边和投影。
private struct PaperBackground: View {
    let increasedContrast: Bool

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.panelCorner, style: .continuous)
    }

    var body: some View {
        shape.fill(Theme.paper)
            .overlay(
                shape.strokeBorder(
                    increasedContrast ? Theme.strongHairline : Theme.hairline,
                    lineWidth: increasedContrast ? 1.5 : 0.5
                )
            )
            // 半径 + 偏移不超过透明边 windowMargin，投影不被裁。
            .shadow(color: .black.opacity(0.22), radius: 16, y: 6)
    }
}

enum SwitcherMetrics {
    static let cardWidth: CGFloat = 220
    static let thumbHeight: CGFloat = 138
    /// 名签里文字的最大宽度；加上左右各 12 的内边距，名签最宽 212，
    /// 相邻名签之间至少 14 + 8 = 22pt，大于 glassMergeSpacing，静止时不会融成一片。
    static let captionTextWidth: CGFloat = 188
    static let captionTopGap: CGFloat = 8
    /// 「印」与名签的间距，小于 glassMergeSpacing：静止时两者融成一滴。
    static let sealGap: CGFloat = 4
    static let sealHeight: CGFloat = 14
    /// 缩略图 138 + 8 + 名签约 42 + 4 + 印 14，留 2pt 余量。
    static let cardHeight: CGFloat = 208
    static let spacing: CGFloat = 14
    static let panelPadding: CGFloat = 22
    static let verticalPadding: CGFloat = 18
    static let hintSpacing: CGFloat = 12
    static let hintHeight: CGFloat = 26
    /// 滚动内容上下的余量：选中卡片抬起、玻璃高光不被滚动视图裁掉。
    static let stripVerticalInset: CGFloat = 10
    /// 窗口四周的透明边。
    static let windowMargin: CGFloat = 24
    /// GlassEffectContainer 的融合距离。
    static let glassMergeSpacing: CGFloat = 12
    /// 卡片之外的固定高度：上下内边距 + 提示条 + 滚动内容上下余量。
    static let chromeHeight: CGFloat = verticalPadding * 2 + hintSpacing + hintHeight + stripVerticalInset * 2

    static var geometry: PanelGeometry.Metrics {
        PanelGeometry.Metrics(
            cardWidth: Double(cardWidth), cardHeight: Double(cardHeight), cardSpacing: Double(spacing),
            panelPadding: Double(panelPadding), chromeHeight: Double(chromeHeight), margin: Double(windowMargin)
        )
    }
}

private struct WindowCard: View {
    let item: SwitcherViewModel.Item
    let thumbnail: NSImage?
    let isSelected: Bool
    let appearance: PanelAppearance
    let namespace: Namespace.ID

    private var isGlass: Bool { appearance.surface == .glass }
    private var highContrast: Bool { appearance.increasedContrast }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                preview
                appIcon
            }
            .scaleEffect(CGFloat(isSelected ? 1 : appearance.unselectedScale))
            .offset(y: CGFloat(isSelected ? -appearance.selectedLift : 0))
            caption
                .padding(.top, SwitcherMetrics.captionTopGap)
            seal
                .padding(.top, SwitcherMetrics.sealGap)
        }
        .frame(width: SwitcherMetrics.cardWidth, height: SwitcherMetrics.cardHeight, alignment: .top)
    }

    // MARK: 缩略图（内容层，不上玻璃；变淡、降饱和只作用在这里）

    private var preview: some View {
        RoundedRectangle(cornerRadius: Theme.thumbCorner, style: .continuous)
            .fill(Color.primary.opacity(0.06))
            .overlay(thumbnailOrIcon.padding(4))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.thumbCorner, style: .continuous)
                    .strokeBorder(previewStroke, lineWidth: highContrast ? 1.5 : 1)
            )
            .frame(width: SwitcherMetrics.cardWidth, height: SwitcherMetrics.thumbHeight)
            .saturation(previewSaturation)
            .opacity(isSelected ? 1 : appearance.unselectedOpacity)
    }

    private var previewSaturation: Double {
        let base = item.isMinimized ? 0.3 : 1
        return isSelected ? base : min(base, appearance.unselectedSaturation)
    }

    private var previewStroke: Color {
        if isSelected { return Theme.cinnabar.opacity(highContrast ? 1 : 0.55) }
        return highContrast ? Theme.strongHairline : Theme.hairline
    }

    @ViewBuilder
    private var thumbnailOrIcon: some View {
        if let thumbnail {
            Image(nsImage: thumbnail)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Theme.thumbCorner - 3, style: .continuous))
        } else if let icon = item.icon {
            Image(nsImage: icon).resizable().frame(width: 64, height: 64).opacity(0.85)
        }
    }

    @ViewBuilder
    private var appIcon: some View {
        if thumbnail != nil, let icon = item.icon {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 30, height: 30)
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                .offset(x: -6, y: 8)
        }
    }

    // MARK: 名签（玻璃风格下：文字直接放在玻璃上）

    private var caption: some View {
        VStack(spacing: 2) {
            Text(item.title)
                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(titleColor)
            Text(item.isMinimized ? "\(item.appName) · \(L10n.switcherMinimized)" : item.appName)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .frame(maxWidth: SwitcherMetrics.captionTextWidth)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .modifier(GlassChip(
            enabled: isGlass, id: .caption(item.id),
            namespace: namespace, transition: appearance.motion.glassTransition
        ))
    }

    /// 玻璃上的标题不用朱砂：玻璃透明度在系统里可调，朱砂字在最透明那端不保证可读。
    /// 选中由粗体 + 「印」表达；宣纸风格保持原来的朱砂标题。
    private var titleColor: Color {
        isSelected && !isGlass ? Theme.cinnabar : .primary
    }

    // MARK: 选中标记

    @ViewBuilder
    private var seal: some View {
        if isGlass {
            glassSeal
        } else {
            paperSeal
        }
    }

    /// 「印」：一颗朱砂点放在小玻璃胶囊上（颜色在内容层，玻璃本身不染色）。
    /// 所有卡片共用 GlassID.seal；用默认的 matchedGeometry 过渡，选中项变化时从旧名签脱开、流到新名签上融合。
    private var glassSeal: some View {
        ZStack {
            if isSelected {
                Circle()
                    .fill(Theme.cinnabar)
                    .frame(width: 6, height: 6)
                    .frame(width: 26, height: SwitcherMetrics.sealHeight)
                    .modifier(GlassChip(
                        enabled: true, id: .seal, namespace: namespace, transition: .matchedGeometry
                    ))
            }
        }
        .frame(height: SwitcherMetrics.sealHeight)
    }

    private var paperSeal: some View {
        Capsule()
            .fill(Theme.cinnabar)
            .frame(width: isSelected ? 36 : 0, height: 3)
            .frame(height: SwitcherMetrics.sealHeight)
    }
}
