import SwiftUI
import SwitcherCore

/// 底部键帽化操作提示：文字与微型键帽胶囊交替排列。
/// 片段由 `KeycapTemplate`（SwitcherCore）从本地化模板拆出，中英文语序各自由模板决定。
struct KeycapHintBar: View {
    let tokens: [HintToken]
    let palette: InkPalette

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(tokens.enumerated()), id: \.offset) { _, token in
                tokenView(token)
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(palette.secondaryText)
        .lineLimit(1)
        .padding(.horizontal, 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(KeycapTemplate.plainText(tokens))
    }

    @ViewBuilder
    private func tokenView(_ token: HintToken) -> some View {
        switch token {
        case let .text(value):
            Text(value)
        case let .key(value):
            Keycap(label: value, palette: palette)
        }
    }
}

/// 紧凑的微键帽胶囊，如 `⌥`、`Tab`、`← →`、`Esc`。
struct Keycap: View {
    let label: String
    let palette: InkPalette

    private var shape: Capsule { Capsule(style: .continuous) }

    var body: some View {
        Text(label)
            .font(.system(size: 10.5, weight: .medium, design: .rounded))
            .foregroundStyle(palette.keycapText)
            .padding(.horizontal, 6)
            .frame(minWidth: 20, minHeight: 17)
            .background(shape.fill(palette.keycapFill))
            .overlay(shape.strokeBorder(palette.keycapStroke, lineWidth: 0.6))
            .fixedSize()
    }
}

/// 空状态：朱砂小竖线 + 衬线文案，不是玻璃。
struct EmptyStateCard: View {
    let palette: InkPalette

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
    }

    var body: some View {
        HStack(spacing: 10) {
            Capsule()
                .fill(palette.accent)
                .frame(width: 3, height: 20)
                .accessibilityHidden(true)
            Text(L10n.switcherEmpty)
                .font(.system(size: 14, weight: .medium, design: .serif))
                .foregroundStyle(palette.primaryText)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(shape.fill(palette.emptyCardFill))
        .overlay(shape.strokeBorder(palette.thumbHairline, lineWidth: 0.75))
    }
}
