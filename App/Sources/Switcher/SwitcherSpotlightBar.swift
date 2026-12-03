import SwiftUI
import SwitcherCore

/// 顶部「朱批聚焦栏」：贴合托盘顶部的全宽编辑栏，不套外层玻璃胶囊。
///
/// 左：当前窗口的应用图标；中：完整标题（已收起时附小标）+「应用名 · 模式说明」；
/// 右：朱砂印章风格序号牌（如 `02 / 07`）。卡片上不再重复写应用名，由这里完整呈现。
struct SpotlightBarView: View {
    let item: SwitcherViewModel.Item
    let current: Int
    let total: Int
    let scope: SwitcherScope
    let palette: InkPalette

    var body: some View {
        HStack(spacing: 12) {
            appIcon
            VStack(alignment: .leading, spacing: 3) {
                titleLine
                detailLine
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            IndexSeal(current: current, total: total, palette: palette)
        }
        .accessibilityElement(children: .combine)
    }

    private var appIcon: some View {
        ZStack {
            if let icon = item.icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
            } else {
                Image(systemName: "macwindow")
                    .font(.system(size: 18))
                    .foregroundStyle(palette.secondaryText)
            }
        }
        .frame(width: SwitcherMetrics.spotlightIconSize, height: SwitcherMetrics.spotlightIconSize)
        .shadow(color: .black.opacity(palette.isDark ? 0.40 : 0.18), radius: 3, y: 1.5)
        .accessibilityHidden(true)
    }

    private var titleLine: some View {
        HStack(spacing: 6) {
            Text(item.title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)
            if item.isMinimized {
                MinimizedTag(palette: palette)
            }
        }
    }

    private var detailLine: some View {
        HStack(spacing: 4) {
            Text(item.appName)
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
                .truncationMode(.tail)
            Text(verbatim: "·")
                .foregroundStyle(palette.secondaryText)
            Text(scopeText)
                .fontWeight(scope.isEmphasized ? .semibold : .regular)
                .foregroundStyle(scope.isEmphasized ? palette.accent : palette.secondaryText)
                .lineLimit(1)
                .fixedSize()
        }
        .font(.system(size: 11))
    }

    private var scopeText: String {
        switch scope {
        case .allApps: return L10n.switcherScopeAll
        case .frontApp: return L10n.switcherScopeFrontApp
        }
    }
}

/// 聚焦栏标题旁的轻胶囊小标「已收起」。
struct MinimizedTag: View {
    let palette: InkPalette

    var body: some View {
        Text(L10n.switcherMinimized)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(palette.secondaryText)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(palette.tagFill))
            .overlay(Capsule().strokeBorder(palette.tagStroke, lineWidth: 0.6))
            .fixedSize()
    }
}

/// 朱砂印章序号牌：两位补零等宽数字。浅色为朱砂淡底 + 细描边 + 深朱砂字，
/// 深色为朱砂暗底 + 亮朱砂描边与字色。
struct IndexSeal: View {
    let current: Int
    let total: Int
    let palette: InkPalette

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
    }

    var body: some View {
        Text(SpotlightCounter.text(current: current, total: total))
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(palette.sealText)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(shape.fill(palette.sealFill))
            .overlay(shape.strokeBorder(palette.sealStroke, lineWidth: palette.increasedContrast ? 1.4 : 0.9))
            .fixedSize()
            .accessibilityLabel(Text(verbatim: "\(current) / \(total)"))
    }
}
