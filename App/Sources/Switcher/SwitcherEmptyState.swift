import SwiftUI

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
