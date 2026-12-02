import SwiftUI
import SwitcherCore

/// 横向缩略图条。造型：液态玻璃或宣纸面板，选中卡片微微抬起，下方一枚朱砂「印」条。
struct SwitcherView: View {
    @ObservedObject var model: SwitcherViewModel
    @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency
    @Environment(\.colorSchemeContrast) private var envContrast

    /// SwiftUI 环境值与 NSWorkspace 读数任一为真就算开启，非激活面板里也不会漏。
    private var appearance: PanelAppearance {
        PanelAppearance.resolve(
            style: model.panelStyle,
            reduceTransparency: envReduceTransparency || model.reduceTransparency,
            increaseContrast: envContrast == .increased || model.increaseContrast
        )
    }

    var body: some View {
        VStack(spacing: 12) {
            if model.items.isEmpty {
                emptyState
            } else {
                strip
            }
            Text(L10n.switcherHint)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, SwitcherMetrics.panelPadding)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PanelBackground(appearance: appearance))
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
                            highContrast: appearance.increasedContrast
                        )
                        .id(item.id)
                    }
                }
                .padding(.vertical, 6)
            }
            .onChange(of: model.selection) { _, newValue in
                guard let newValue, model.items.indices.contains(newValue) else { return }
                withAnimation(.easeOut(duration: 0.12)) {
                    proxy.scrollTo(model.items[newValue].id, anchor: .center)
                }
            }
        }
    }

    private var emptyState: some View {
        Label(L10n.switcherEmpty, systemImage: "rectangle.dashed")
            .font(.system(size: 14, weight: .medium, design: .serif))
            .foregroundStyle(.secondary)
            .frame(width: 320, height: 90)
    }
}

/// 面板底子。玻璃只当背景层，缩略图和文字画在它上面，不受玻璃折射影响。
private struct PanelBackground: View {
    let appearance: PanelAppearance

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.panelCorner, style: .continuous)
    }

    var body: some View {
        surface
            .overlay(
                shape.strokeBorder(
                    appearance.increasedContrast ? Theme.strongHairline : Theme.hairline,
                    lineWidth: appearance.increasedContrast ? 1.5 : 0.5
                )
            )
            // 玻璃自带阴影和高光，只给纸面补投影。
            .shadow(color: .black.opacity(appearance.surface == .glass ? 0 : 0.22), radius: 24, y: 10)
    }

    @ViewBuilder
    private var surface: some View {
        switch appearance.surface {
        case .glass:
            Color.clear.glassEffect(.regular.tint(Theme.glassTint), in: shape)
        case .translucentPaper:
            shape.fill(.ultraThinMaterial).overlay(shape.fill(Theme.paperTint))
        case .solidPaper:
            shape.fill(Theme.paper)
        }
    }
}

enum SwitcherMetrics {
    static let cardWidth: CGFloat = 220
    static let thumbHeight: CGFloat = 138
    static let cardHeight: CGFloat = 196
    static let spacing: CGFloat = 14
    static let panelPadding: CGFloat = 22
    /// 卡片之外的固定高度：上下内边距 + 提示文字。
    static let chromeHeight: CGFloat = 18 * 2 + 12 + 16 + 12
}

private struct WindowCard: View {
    let item: SwitcherViewModel.Item
    let thumbnail: NSImage?
    let isSelected: Bool
    let highContrast: Bool

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                preview
                appIcon
            }
            caption
            seal
        }
        .frame(width: SwitcherMetrics.cardWidth, height: SwitcherMetrics.cardHeight)
        .scaleEffect(isSelected ? 1.0 : 0.94)
        .opacity(isSelected ? 1.0 : (highContrast ? 0.9 : 0.72))
        .offset(y: isSelected ? -3 : 0)
        .animation(.spring(response: 0.22, dampingFraction: 0.82), value: isSelected)
    }

    private var preview: some View {
        RoundedRectangle(cornerRadius: Theme.thumbCorner, style: .continuous)
            .fill(Color.primary.opacity(0.06))
            .overlay(thumbnailOrIcon.padding(4))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.thumbCorner, style: .continuous)
                    .strokeBorder(previewStroke, lineWidth: highContrast ? 1.5 : 1)
            )
            .frame(width: SwitcherMetrics.cardWidth, height: SwitcherMetrics.thumbHeight)
            .saturation(item.isMinimized ? 0.3 : 1)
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

    private var caption: some View {
        VStack(spacing: 2) {
            Text(item.title)
                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Theme.cinnabar : .primary)
            Text(item.isMinimized ? "\(item.appName) · \(L10n.switcherMinimized)" : item.appName)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .frame(maxWidth: SwitcherMetrics.cardWidth - 8)
    }

    private var seal: some View {
        Capsule()
            .fill(Theme.cinnabar)
            .frame(width: isSelected ? 36 : 0, height: 3)
    }
}
