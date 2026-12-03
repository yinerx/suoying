import AppKit
import SwiftUI

/// 首次启动的权限引导。权限状态由 `PermissionMonitor` 提供（只在窗口可见时轮询）。
struct OnboardingView: View {
    @ObservedObject var monitor: PermissionMonitor
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            PermissionCard(
                kind: .accessibility,
                symbol: "accessibility",
                title: L10n.permAccessibilityTitle,
                detail: L10n.permAccessibilityDetail,
                granted: monitor.accessibility
            )
            PermissionCard(
                kind: .screenRecording,
                symbol: "rectangle.dashed.badge.record",
                title: L10n.permScreenTitle,
                detail: L10n.permScreenDetail,
                granted: monitor.screenRecording
            )
            footer
                .padding(.top, 2)
        }
        // 顶部留给透明标题栏的红绿灯按钮（安全区由系统让出），这里只补一点呼吸感。
        .padding(.horizontal, 28)
        .padding(.top, 6)
        .padding(.bottom, 24)
        .frame(width: 520)
        // 背景默认忽略安全区：宣纸底色一直铺到标题栏下面。
        .background(Theme.paper)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: monitor.accessibility)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: monitor.screenRecording)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 56, height: 56)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.onboardingTitle)
                    .font(.system(size: 22, weight: .semibold, design: .serif))
                Text(L10n.onboardingSubtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if monitor.allGranted {
            readyFooter
        } else {
            pendingFooter
        }
    }

    /// 两项都已授权：明确的正向就绪提示，不再强调「重启」。
    private var readyFooter: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 17))
                .foregroundStyle(Theme.jade)
                .accessibilityHidden(true)
            Text(L10n.onboardingReady)
                .font(.callout.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            doneButton
        }
    }

    /// 还有权限没给：提示勾选后若无变化请重启，并给出重启按钮。
    private var pendingFooter: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.onboardingRelaunchHint)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(L10n.onboardingRelaunch) { PermissionCenter.relaunch() }
                Spacer()
                doneButton
            }
        }
    }

    private var doneButton: some View {
        Button(L10n.onboardingDone, action: onClose)
            .keyboardShortcut(.defaultAction)
            .tint(Theme.cinnabar)
    }
}

/// 一项权限的分组卡片：轻描边圆角底。已授权时玉色对勾 + 徽标、收起操作按钮；
/// 未授权时琥珀色「待授权」标 + 请求 / 打开系统设置按钮。
private struct PermissionCard: View {
    let kind: PermissionCenter.Kind
    let symbol: String
    let title: String
    let detail: String
    let granted: Bool

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: granted ? "checkmark.circle.fill" : symbol)
                .font(.system(size: 22))
                .frame(width: 30)
                .foregroundStyle(granted ? Theme.jade : Color.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(title).font(.headline)
                    StatusPill(granted: granted)
                }
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !granted { actions }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(shape.fill(Color.primary.opacity(0.03)))
        .overlay(shape.strokeBorder(borderColor, lineWidth: granted ? 1 : 0.75))
    }

    private var borderColor: Color {
        granted ? Theme.jade.opacity(0.40) : Theme.hairline
    }

    private var actions: some View {
        HStack {
            Button(L10n.permRequest) { PermissionCenter.request(kind) }
            Button(L10n.permOpenSettings) { PermissionCenter.openSettings(kind) }
        }
        .padding(.top, 4)
    }
}

private struct StatusPill: View {
    let granted: Bool

    private var tint: Color { granted ? Theme.jade : Theme.amber }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: granted ? "checkmark" : "hourglass")
                .font(.system(size: 9, weight: .bold))
            Text(granted ? L10n.permGranted : L10n.permPending)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(Capsule().fill(tint.opacity(0.16)))
        .foregroundStyle(tint)
    }
}
