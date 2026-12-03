import SwiftUI
import SwitcherCore

/// 多行自适应窗口切换面板。
///
/// 液态玻璃风格（方案 5 · 浮光叠檐）：
/// 底层是一整块中性暮色石英调液态玻璃大托盘，稳稳托住全部缩略图与文字；
/// 顶部居中一枚聚焦胶囊显示当前窗口名与序号，卡片下方保留独立浮玻名签，
/// 选中项名签提亮并与下方朱砂圆印在同一个 `GlassEffectContainer` 里融为一滴。
///
/// 宣纸风格：
/// 沿用不透明纸色整块底子（不用材质模糊），同样支持多行换行、末行居中、顶部聚焦条与纵向滚动。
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

    private var isGlass: Bool { appearance.surface == .glass }

    private var layout: PanelGeometry.Layout {
        model.layout(using: SwitcherMetrics.geometry)
    }

    var body: some View {
        surface
            // 窗口四周的透明边：玻璃高光、融合形变、光边投影和抬起动画不会被窗口边界裁掉。
            .padding(SwitcherMetrics.windowMargin)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(appearance.motion.presentationAnimation, value: model.isPresented)
            .animation(appearance.motion.selectionAnimation, value: model.selection)
    }

    @ViewBuilder
    private var surface: some View {
        switch appearance.surface {
        case .glass:
            ZStack {
                // 底层大托盘单独放在常驻容器里：出现 / 消失走 materialize，不与上层浮玻名签融合。
                GlassEffectContainer(spacing: 0) {
                    ZStack {
                        if model.isPresented {
                            FloatingEavesBackground(
                                increasedContrast: appearance.increasedContrast,
                                transition: appearance.motion.glassTransition
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                // 上层浮玻元素（顶部聚焦胶囊、名签、融滴朱砂印、底部提示）共用同一融合容器。
                GlassEffectContainer(spacing: SwitcherMetrics.glassMergeSpacing) {
                    ZStack {
                        if model.isPresented {
                            stack
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .environment(\.colorScheme, .dark)
        case .paper:
            ZStack {
                if model.isPresented {
                    stack.background(PaperBackground(increasedContrast: appearance.increasedContrast))
                }
            }
        }
    }

    @ViewBuilder
    private var stack: some View {
        if model.items.isEmpty {
            VStack(spacing: SwitcherMetrics.hintSpacing) {
                emptyState
                hint
            }
            .padding(.vertical, SwitcherMetrics.bottomPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                spotlightBar
                    .padding(.bottom, SwitcherMetrics.spotlightSpacing)
                cardGrid
                hint
                    .padding(.top, SwitcherMetrics.hintSpacing)
            }
            .padding(.top, SwitcherMetrics.topPadding)
            .padding(.bottom, SwitcherMetrics.bottomPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: 顶部聚焦胶囊

    @ViewBuilder
    private var spotlightBar: some View {
        if let active = activeEntry {
            let maxSpotlightWidth = min(
                max(CGFloat(layout.contentSize.width) - SwitcherMetrics.panelPadding * 2, 220),
                SwitcherMetrics.spotlightMaxWidth
            )
            SpotlightBarView(
                item: active.item,
                currentNumber: active.index + 1,
                totalCount: model.items.count,
                isGlass: isGlass,
                maxWidth: maxSpotlightWidth,
                namespace: glassNamespace,
                transition: appearance.motion.glassTransition
            )
            .frame(height: SwitcherMetrics.spotlightHeight)
        }
    }

    private var activeEntry: (index: Int, item: SwitcherViewModel.Item)? {
        guard !model.items.isEmpty else { return nil }
        let raw = model.selection ?? 0
        let clamped = min(max(raw, 0), model.items.count - 1)
        return (clamped, model.items[clamped])
    }

    // MARK: 多行换行卡片网格（超出屏幕高度时纵向滚动）

    @ViewBuilder
    private var cardGrid: some View {
        if layout.scrollsVertically {
            scrollableGrid
        } else {
            gridRows
                .padding(.horizontal, SwitcherMetrics.panelPadding)
                .padding(.vertical, SwitcherMetrics.gridVerticalInset)
        }
    }

    private var scrollableGrid: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                gridRows
                    .padding(.horizontal, SwitcherMetrics.panelPadding)
                    .padding(.vertical, SwitcherMetrics.gridVerticalInset)
                    .frame(maxWidth: .infinity)
            }
            .frame(height: CGFloat(layout.gridViewportHeight))
            .onAppear {
                scrollToSelection(proxy, selection: model.selection)
            }
            .onChange(of: model.selection) { _, newValue in
                scrollToSelection(proxy, selection: newValue)
            }
        }
    }

    private var gridRows: some View {
        VStack(alignment: .center, spacing: SwitcherMetrics.rowSpacing) {
            ForEach(layout.rows, id: \.index) { row in
                cardRow(for: row)
                    .id(row.index)
            }
        }
    }

    private func cardRow(for row: PanelGeometry.Row) -> some View {
        HStack(spacing: SwitcherMetrics.spacing) {
            ForEach(rowEntries(for: row)) { entry in
                WindowCard(
                    item: entry.item,
                    thumbnail: entry.item.windowID.flatMap { model.thumbnails[$0] },
                    isSelected: entry.index == model.selection,
                    appearance: appearance,
                    namespace: glassNamespace
                )
            }
        }
    }

    private func rowEntries(for row: PanelGeometry.Row) -> [IndexedItem] {
        row.range.compactMap { index in
            guard model.items.indices.contains(index) else { return nil }
            return IndexedItem(index: index, item: model.items[index])
        }
    }

    private func scrollToSelection(_ proxy: ScrollViewProxy, selection: Int?) {
        guard let selection,
              let rowIndex = PanelGeometry.rowIndex(for: selection, columns: layout.columns)
        else { return }
        guard appearance.motion == .fluid else {
            proxy.scrollTo(rowIndex, anchor: .center)
            return
        }
        withAnimation(.easeOut(duration: 0.14)) {
            proxy.scrollTo(rowIndex, anchor: .center)
        }
    }

    // MARK: 底部操作提示与空状态

    private var hint: some View {
        Text(L10n.switcherHint)
            .font(.system(size: 11))
            .foregroundStyle(isGlass ? Theme.eavesHintText : Color.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(height: SwitcherMetrics.hintHeight)
            .modifier(GlassChip(
                enabled: isGlass,
                id: .hint,
                tint: Theme.eavesPillTint,
                namespace: glassNamespace,
                transition: appearance.motion.glassTransition
            ))
    }

    private var emptyState: some View {
        Label(L10n.switcherEmpty, systemImage: "rectangle.dashed")
            .font(.system(size: 14, weight: .medium, design: .serif))
            .foregroundStyle(isGlass ? Theme.eavesPrimaryText : Color.secondary)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .modifier(GlassChip(
                enabled: isGlass,
                id: .empty,
                tint: Theme.eavesPillTint,
                namespace: glassNamespace,
                transition: appearance.motion.glassTransition
            ))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct IndexedItem: Identifiable {
    let index: Int
    let item: SwitcherViewModel.Item
    var id: WindowIdentity { item.id }
}

/// glassEffectID 用的标识。同一个命名空间里只用这一种类型。
enum GlassID: Hashable, Sendable {
    case spotlight
    case caption(WindowIdentity)
    /// 选中标记「印」：所有卡片共用这一个 ID，选中项变化时在卡片与行之间流动融合。
    case seal
    case hint
    case empty
}

/// 把内容放到带染色的 `.regular` 胶囊玻璃上。宣纸风格下原样返回内容。
private struct GlassChip: ViewModifier {
    let enabled: Bool
    let id: GlassID
    let tint: Color
    let namespace: Namespace.ID
    let transition: GlassEffectTransition

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .glassEffect(.regular.tint(tint), in: Capsule())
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
        self == .fluid ? .spring(response: 0.34, dampingFraction: 0.72) : nil
    }
}

/// 方案 5「浮光叠檐」底层玻璃大托盘：中性暮色石英调 `.glassEffect`，边缘叠一道极细定向高光线。
private struct FloatingEavesBackground: View {
    let increasedContrast: Bool
    let transition: GlassEffectTransition

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.glassPanelCorner, style: .continuous)
    }

    private var rimGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color.white.opacity(increasedContrast ? 0.78 : 0.48),
                Color.white.opacity(increasedContrast ? 0.34 : 0.12),
                Color.white.opacity(increasedContrast ? 0.62 : 0.34)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var body: some View {
        Color.clear
            .glassEffect(.regular.tint(Theme.twilightCanopyTint), in: shape)
            .glassEffectTransition(transition)
            .overlay(
                shape.strokeBorder(rimGradient, lineWidth: increasedContrast ? 1.5 : 0.9)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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

/// 面板顶部居中聚焦胶囊：显示当前选中的窗口名、所属应用名与序号（如 `2 / 9`）。
private struct SpotlightBarView: View {
    let item: SwitcherViewModel.Item
    let currentNumber: Int
    let totalCount: Int
    let isGlass: Bool
    let maxWidth: CGFloat
    let namespace: Namespace.ID
    let transition: GlassEffectTransition

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(isGlass ? Theme.cinnabarHighlight : Theme.cinnabar)
                .frame(width: 7, height: 7)
                .shadow(color: Theme.cinnabar.opacity(isGlass ? 0.8 : 0.35), radius: 4)
            Text(item.title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(isGlass ? Theme.eavesPrimaryText : Color.primary)
                .lineLimit(1)
                .truncationMode(.tail)
            Text("· \(item.appName)")
                .font(.system(size: 11.5))
                .foregroundStyle(isGlass ? Theme.eavesSecondaryText : Color.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 14)
            indexBadge
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(minWidth: min(SwitcherMetrics.spotlightMinWidth, maxWidth), maxWidth: maxWidth)
        .modifier(SpotlightSurfaceModifier(
            isGlass: isGlass, namespace: namespace, transition: transition
        ))
    }

    private var indexBadge: some View {
        Text("\(currentNumber) / \(totalCount)")
            .font(.system(size: 11, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(isGlass ? Theme.eavesPrimaryText : Color.secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 2.5)
            .background(
                Capsule().fill(isGlass ? Color.black.opacity(0.26) : Color.primary.opacity(0.08))
            )
            .fixedSize(horizontal: true, vertical: false)
    }
}

private struct SpotlightSurfaceModifier: ViewModifier {
    let isGlass: Bool
    let namespace: Namespace.ID
    let transition: GlassEffectTransition

    @ViewBuilder
    func body(content: Content) -> some View {
        if isGlass {
            content
                .glassEffect(.regular.tint(Theme.eavesPillTint), in: Capsule())
                .glassEffectID(GlassID.spotlight, in: namespace)
                .glassEffectTransition(transition)
        } else {
            content
                .background(Capsule().fill(Color.primary.opacity(0.05)))
                .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.5))
        }
    }
}

enum SwitcherMetrics {
    static let cardWidth: CGFloat = 212
    static let thumbHeight: CGFloat = 132
    /// 名签文字最大宽度；加上左右各 14 内边距最宽 200，相邻卡片间距 18，
    /// 相邻名签间隙至少 30pt，远大于 glassMergeSpacing（14pt），静止时绝不横向粘连。
    static let captionTextWidth: CGFloat = 172
    static let captionTopGap: CGFloat = 10
    /// 「印」与名签的间距，远小于 glassMergeSpacing：选中时两者融为一滴。
    static let sealGap: CGFloat = 3
    static let sealHeight: CGFloat = 14
    /// 缩略图 132 + 10 + 名签约 41 + 3 + 印 14 = 200，留 4pt 余量。
    static let cardHeight: CGFloat = 204
    static let spacing: CGFloat = 18
    static let rowSpacing: CGFloat = 18
    static let maxColumns = 5
    static let panelPadding: CGFloat = 26
    static let topPadding: CGFloat = 20
    static let bottomPadding: CGFloat = 18
    static let spotlightHeight: CGFloat = 32
    static let spotlightSpacing: CGFloat = 14
    static let spotlightMinWidth: CGFloat = 340
    static let spotlightMaxWidth: CGFloat = 460
    static let hintSpacing: CGFloat = 12
    static let hintHeight: CGFloat = 28
    /// 网格上下预留的余量：选中卡片抬起、朱砂光边阴影与融滴高光不被裁掉。
    static let gridVerticalInset: CGFloat = 10
    /// 窗口四周的透明边。
    static let windowMargin: CGFloat = 24
    /// GlassEffectContainer 的融合距离。
    static let glassMergeSpacing: CGFloat = 14
    /// 卡片网格之外的固定高度：上下内边距 + 顶部聚焦条与间距 + 底部提示条与间距。
    static let topChrome: CGFloat = topPadding + spotlightHeight + spotlightSpacing
    static let bottomChrome: CGFloat = hintSpacing + hintHeight + bottomPadding
    static let chromeHeight: CGFloat = topChrome + bottomChrome

    static var geometry: PanelGeometry.Metrics {
        PanelGeometry.Metrics(
            cardWidth: Double(cardWidth),
            cardHeight: Double(cardHeight),
            cardSpacing: Double(spacing),
            rowSpacing: Double(rowSpacing),
            maxColumns: maxColumns,
            panelPadding: Double(panelPadding),
            gridVerticalInset: Double(gridVerticalInset),
            chromeHeight: Double(chromeHeight),
            margin: Double(windowMargin)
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
            .scaleEffect(cardScale)
            .offset(y: CGFloat(isSelected ? -appearance.selectedLift : 0))
            caption
                .padding(.top, SwitcherMetrics.captionTopGap)
            seal
                .padding(.top, SwitcherMetrics.sealGap)
        }
        .frame(width: SwitcherMetrics.cardWidth, height: SwitcherMetrics.cardHeight, alignment: .top)
    }

    private var cardScale: CGFloat {
        guard appearance.motion == .fluid else { return 1 }
        return CGFloat(isSelected ? 1.02 : appearance.unselectedScale)
    }

    // MARK: 缩略图（内容层，不上玻璃；选中时亮起朱砂光边）

    private var preview: some View {
        RoundedRectangle(cornerRadius: Theme.thumbCorner, style: .continuous)
            .fill(isGlass ? Color.white.opacity(0.08) : Color.primary.opacity(0.06))
            .overlay(thumbnailOrIcon.padding(3))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.thumbCorner, style: .continuous)
                    .strokeBorder(previewStroke, lineWidth: previewLineWidth)
            )
            .frame(width: SwitcherMetrics.cardWidth, height: SwitcherMetrics.thumbHeight)
            .shadow(color: previewShadowColor, radius: previewShadowRadius, y: 4)
            .saturation(previewSaturation)
            .opacity(isSelected ? 1 : appearance.unselectedOpacity)
    }

    private var previewSaturation: Double {
        let base = item.isMinimized ? 0.3 : 1
        return isSelected ? base : min(base, appearance.unselectedSaturation)
    }

    private var previewLineWidth: CGFloat {
        if isSelected { return highContrast ? 2.2 : 1.8 }
        return highContrast ? 1.5 : 1.0
    }

    private var previewStroke: Color {
        if isSelected {
            return isGlass ? Theme.cinnabarHighlight : Theme.cinnabar.opacity(highContrast ? 1 : 0.72)
        }
        if isGlass {
            return highContrast ? Theme.eavesStrongBorder : Theme.eavesBorder
        }
        return highContrast ? Theme.strongHairline : Theme.hairline
    }

    private var previewShadowColor: Color {
        if isSelected { return Theme.cinnabar.opacity(isGlass ? 0.34 : 0.18) }
        return isGlass ? Color.black.opacity(0.24) : .clear
    }

    private var previewShadowRadius: CGFloat {
        isSelected ? 12 : 8
    }

    @ViewBuilder
    private var thumbnailOrIcon: some View {
        if let thumbnail {
            Image(nsImage: thumbnail)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Theme.thumbCorner - 2, style: .continuous))
        } else if let icon = item.icon {
            Image(nsImage: icon).resizable().frame(width: 60, height: 60).opacity(0.88)
        }
    }

    @ViewBuilder
    private var appIcon: some View {
        if thumbnail != nil, let icon = item.icon {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 30, height: 30)
                .shadow(color: .black.opacity(0.36), radius: 4, y: 2)
                .offset(x: -5, y: 7)
        }
    }

    // MARK: 名签（玻璃风格下选中项提亮为暖白浮玻，未选中项为轻暮色浮玻）

    private var caption: some View {
        VStack(spacing: 2) {
            Text(item.title)
                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(titleColor)
            Text(item.isMinimized ? "\(item.appName) · \(L10n.switcherMinimized)" : item.appName)
                .font(.system(size: 10))
                .foregroundStyle(subtitleColor)
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .frame(maxWidth: SwitcherMetrics.captionTextWidth)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .modifier(CaptionGlassModifier(
            enabled: isGlass,
            isSelected: isSelected,
            id: .caption(item.id),
            namespace: namespace,
            transition: appearance.motion.glassTransition
        ))
    }

    private var titleColor: Color {
        if isGlass {
            return isSelected ? Theme.inkPrimary : Theme.eavesPrimaryText
        }
        return isSelected ? Theme.cinnabar : .primary
    }

    private var subtitleColor: Color {
        if isGlass {
            return isSelected ? Theme.inkSecondary : Theme.eavesSecondaryText
        }
        return .secondary
    }

    // MARK: 选中标记「印」

    @ViewBuilder
    private var seal: some View {
        if isGlass {
            glassSeal
        } else {
            paperSeal
        }
    }

    /// 浮光叠檐的「印」：与选中名签共用暖白玻璃染色与 `.light` 外观，间距 3pt 融成一滴。
    private var glassSeal: some View {
        ZStack {
            if isSelected {
                Circle()
                    .fill(Theme.cinnabar)
                    .frame(width: 6.5, height: 6.5)
                    .frame(width: 28, height: SwitcherMetrics.sealHeight)
                    .glassEffect(.regular.tint(Theme.eavesSelectedTint), in: Capsule())
                    .glassEffectID(GlassID.seal, in: namespace)
                    .glassEffectTransition(.matchedGeometry)
                    .environment(\.colorScheme, .light)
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

/// 名签玻璃修饰器：保持固定视图层级结构，选中态切换时不重建节点，只平滑切换暖白提亮与色域。
private struct CaptionGlassModifier: ViewModifier {
    let enabled: Bool
    let isSelected: Bool
    let id: GlassID
    let namespace: Namespace.ID
    let transition: GlassEffectTransition

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .glassEffect(
                    .regular.tint(isSelected ? Theme.eavesSelectedTint : Theme.eavesPillTint),
                    in: Capsule()
                )
                .glassEffectID(id, in: namespace)
                .glassEffectTransition(transition)
                .environment(\.colorScheme, isSelected ? .light : .dark)
        } else {
            content
        }
    }
}
