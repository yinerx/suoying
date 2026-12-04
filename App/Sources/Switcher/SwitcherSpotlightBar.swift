import SwiftUI
import SwitcherCore

/// 顶部「朱批聚焦栏」：贴合托盘顶部的全宽编辑栏，不套外层玻璃胶囊。
///
/// 左：当前窗口的应用图标；右：完整标题（已收起时附小标）+「应用名 · 模式说明」。
/// 卡片上不再重复写应用名，由这里完整呈现。
struct SpotlightBarView: View {
    let item: SwitcherViewModel.Item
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
