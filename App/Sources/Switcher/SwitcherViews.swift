import SwiftUI
import SwitcherCore

/// 多行自适应窗口切换面板 · 方案 C「画卷朱批」：沉浸大预览 + 零冗余分工。
///
/// - 顶部「朱批聚焦栏」：当前窗口的图标、完整标题、应用名 · 模式说明、朱砂印章序号牌；
/// - 中部大缩略图卡片：应用图标内收到缩略图左下角，下方只写单行窗口标题，选中项由底部朱砂短横印标出；
/// - 底部键帽化操作提示。
///
/// 液态玻璃风格「凝露」：一整块清透折光边的玻璃托盘 + 托住文字的凝实芯，选中卡片外包一圈
/// 随选中项流动的玻璃光晕；宣纸风格是不透明纸色整块底子。两种风格共用同一套布局与 `InkPalette` 墨色。
struct SwitcherView: View {
    @ObservedObject var model: SwitcherViewModel
    @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency
    @Environment(\.colorSchemeContrast) private var envContrast
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion
    @Environment(\.colorScheme) private var colorScheme

    /// SwiftUI 环境值与 NSWorkspace 读数任一为真就算开启。
    private var appearance: PanelAppearance {
        PanelAppearance.resolve(
            style: model.panelStyle,
            reduceTransparency: envReduceTransparency || model.reduceTransparency,
            increaseContrast: envContrast == .increased || model.increaseContrast,
            reduceMotion: envReduceMotion || model.reduceMotion
        )
    }

    private var palette: InkPalette {
        InkPalette(
            surface: appearance.surface,
            colorScheme: colorScheme,
            increasedContrast: appearance.increasedContrast
        )
    }

    private var layout: PanelGeometry.Layout {
        model.layout(using: SwitcherMetrics.geometry)
    }

    var body: some View {
        ZStack {
            backdrop
            if appearance.surface == .glass && model.isPresented {
                GlassCore(palette: palette).transition(.opacity)
            }
            if model.isPresented {
                content.transition(.opacity)
            }
        }
        // 窗口四周的透明边：玻璃高光、描边阴影和抬起动画不会被窗口边界裁掉。
        .padding(SwitcherMetrics.windowMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(appearance.motion.presentationAnimation, value: model.isPresented)
    }

    // MARK: 底子

    @ViewBuilder
    private var backdrop: some View {
        switch appearance.surface {
        case .glass:
            // 托盘放在常驻容器里：出现 / 消失走 materialize（减少动态效果时为 identity）。
            GlassEffectContainer(spacing: 0) {
                ZStack {
                    if model.isPresented {
                        GlassTrayBackground(palette: palette, transition: appearance.motion.glassTransition)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .paper:
            if model.isPresented {
                PaperBackground(increasedContrast: appearance.increasedContrast)
                    .transition(.opacity)
            }
        }
    }

    // MARK: 内容

    @ViewBuilder
    private var content: some View {
        if model.items.isEmpty {
            emptyContent
        } else {
            filledContent
        }
    }

    private var filledContent: some View {
        VStack(spacing: 0) {
            spotlight
            SpotlightRule(color: palette.rule)
                .frame(height: SwitcherMetrics.spotlightSpacing)
                .padding(.horizontal, SwitcherMetrics.panelPadding)
            CardGridView(model: model, layout: layout, appearance: appearance, palette: palette)
                .animation(appearance.motion.selectionAnimation, value: model.selection)
            hintBar
                .padding(.top, SwitcherMetrics.hintSpacing)
        }
        .padding(.top, SwitcherMetrics.topPadding)
        .padding(.bottom, SwitcherMetrics.bottomPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyContent: some View {
        VStack(spacing: SwitcherMetrics.hintSpacing) {
            EmptyStateCard(palette: palette)
                .frame(maxHeight: .infinity)
            hintBar
        }
        .padding(.top, SwitcherMetrics.topPadding)
        .padding(.bottom, SwitcherMetrics.bottomPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var spotlight: some View {
        if let active = activeEntry {
            SpotlightBarView(
                item: active.item,
                current: active.index + 1,
                total: model.items.count,
                scope: model.scope,
                palette: palette
            )
            .frame(height: SwitcherMetrics.spotlightHeight)
            .padding(.horizontal, SwitcherMetrics.panelPadding)
        }
    }

    private var activeEntry: (index: Int, item: SwitcherViewModel.Item)? {
        guard !model.items.isEmpty else { return nil }
        let raw = model.selection ?? 0
        let clamped = min(max(raw, 0), model.items.count - 1)
        return (clamped, model.items[clamped])
    }

    /// 单行提示 `← →`，多行提示 `↑ ↓ ← →`；空列表只提示怎么关掉面板。
    private var hintBar: some View {
        let kind = SwitcherHint.kind(itemCount: model.items.count)
        let keys = SwitcherHint.keys(for: kind, rowCount: layout.rowCount)
        let template = kind == .navigate ? L10n.switcherHintNavigate : L10n.switcherHintEmpty
        return KeycapHintBar(tokens: KeycapTemplate.tokens(template, keys: keys), palette: palette)
            .frame(height: SwitcherMetrics.hintHeight)
    }
}

// MARK: - 卡片网格

/// 多行换行卡片网格；超出屏幕高度时纵向滚动，并按滚动位置给上下边缘加渐隐。
struct CardGridView: View {
    @ObservedObject var model: SwitcherViewModel
    let layout: PanelGeometry.Layout
    let appearance: PanelAppearance
    let palette: InkPalette

    /// 滚动网格总是从顶部开始：初始只渐隐底边，之后跟随滚动位置更新。
    @State private var edgeFade = ScrollEdgeFade.atTop
    @Namespace private var haloNamespace

    var body: some View {
        if layout.scrollsVertically {
            scrollableGrid
        } else {
            paddedRows
        }
    }

    private var paddedRows: some View {
        GlassEffectContainer(spacing: 0) { gridRows }
            .padding(.horizontal, SwitcherMetrics.panelPadding)
            .padding(.vertical, SwitcherMetrics.gridVerticalInset)
    }

    private var scrollableGrid: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                paddedRows.frame(maxWidth: .infinity)
            }
            .frame(height: CGFloat(layout.gridViewportHeight))
            .onScrollGeometryChange(for: ScrollEdgeFade.self, of: Self.fadeEdges(for:)) { _, newValue in
                edgeFade = newValue
            }
            // 只在那一侧还有被滚出视口的内容时渐隐，消除硬裁切又不吃掉首末行的选中描边。
            .mask { ScrollEdgeMask(fade: edgeFade) }
            .onAppear {
                scrollToSelection(proxy, selection: model.selection)
            }
            .onChange(of: model.selection) { _, newValue in
                // 鼠标悬停改写的选中项不自动滚动，免得内容在指针下面滑走。
                guard model.scrollsToSelection else { return }
                scrollToSelection(proxy, selection: newValue)
            }
        }
    }

    nonisolated private static func fadeEdges(for geometry: ScrollGeometry) -> ScrollEdgeFade {
        let insets = geometry.contentInsets
        return ScrollEdgeFade.resolve(
            offset: Double(geometry.contentOffset.y + insets.top),
            contentHeight: Double(geometry.contentSize.height + insets.top + insets.bottom),
            viewportHeight: Double(geometry.containerSize.height)
        )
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
                let isSelected = entry.index == model.selection
                WindowCard(
                    item: entry.item,
                    thumbnail: entry.item.windowID.flatMap { model.thumbnails[$0] },
                    isSelected: isSelected,
                    appearance: appearance,
                    palette: palette,
                    onHover: { model.pointerHovered(entry.index) },
                    onClick: { model.pointerClicked(entry.index) }
                )
                .background {
                    if isSelected && appearance.selectionHalo {
                        SelectionHalo(palette: palette, namespace: haloNamespace)
                    }
                }
                .zIndex(isSelected ? 1 : 0)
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
        withAnimation(appearance.motion.scrollAnimation) {
            proxy.scrollTo(rowIndex, anchor: .center)
        }
    }
}

private struct IndexedItem: Identifiable {
    let index: Int
    let item: SwitcherViewModel.Item
    var id: WindowIdentity { item.id }
}

/// 滚动视口的上下渐隐蒙版：不需要渐隐的一侧用实色，保持完全可见。
struct ScrollEdgeMask: View {
    let fade: ScrollEdgeFade

    var body: some View {
        VStack(spacing: 0) {
            edge(fading: fade.fadesTop, from: .clear, to: .black)
            Rectangle().fill(Color.black)
            edge(fading: fade.fadesBottom, from: .black, to: .clear)
        }
    }

    private func edge(fading: Bool, from start: Color, to end: Color) -> some View {
        LinearGradient(
            colors: fading ? [start, end] : [.black, .black],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: SwitcherMetrics.scrollFadeLength)
    }
}

/// 朱批聚焦栏与网格之间的一道细墨线，两端渐隐，像画卷的界栏。
struct SpotlightRule: View {
    let color: Color

    var body: some View {
        LinearGradient(
            colors: [color.opacity(0), color, color, color.opacity(0)],
            startPoint: .leading,
            endPoint: .trailing
        )
        .frame(height: 0.75)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}

// MARK: - 底子

/// 「凝露」玻璃托盘：一整块只带一丝染色的 `.glassEffect(.regular.tint(...))`。
/// 不自绘高光描边，让系统的边缘折射与镜面高光完整透出来；只有增强对比度时补一道描边。
struct GlassTrayBackground: View {
    let palette: InkPalette
    let transition: GlassEffectTransition

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.glassPanelCorner, style: .continuous)
    }

    var body: some View {
        Color.clear
            .glassEffect(.regular.tint(palette.glassTint), in: shape)
            .glassEffectTransition(transition)
            .overlay {
                if palette.increasedContrast {
                    shape.strokeBorder(palette.glassOutline, lineWidth: palette.glassOutlineWidth)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 凝实芯：托盘内一块边缘羽化的纸色 / 墨色内容层，托住聚焦栏、卡片标题与提示条的文字；
/// 芯外留出的一圈是清透的折光边。
struct GlassCore: View {
    let palette: InkPalette

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.glassPanelCorner - Theme.coreInset, style: .continuous)
            .fill(palette.coreFill)
            .padding(Theme.coreInset)
            .blur(radius: Theme.coreFeather)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 选中卡片外的玻璃光晕（类似系统 ⌘Tab 的选中底）。同一个 `glassEffectID` 在卡片之间移动，
/// 由外层 `GlassEffectContainer` 做成液滴流过去的形变；减少动态效果时选中动画为 nil，直接跳到新卡片。
struct SelectionHalo: View {
    let palette: InkPalette
    let namespace: Namespace.ID

    static let glassID = "selection-halo"

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.haloCorner, style: .continuous)
    }

    var body: some View {
        Color.clear
            .glassEffect(.regular.tint(palette.haloTint), in: shape)
            .glassEffectID(Self.glassID, in: namespace)
            .overlay {
                if palette.increasedContrast {
                    shape.strokeBorder(palette.glassOutline, lineWidth: palette.glassOutlineWidth)
                }
            }
            .padding(-Theme.haloInset)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 宣纸风格的整块底子：不透明纸色。不是玻璃，所以可以有描边和投影。
struct PaperBackground: View {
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
