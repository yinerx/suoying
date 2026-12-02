import Combine
import SwiftUI

/// 首次启动的权限引导。每秒轮询一次权限状态。
struct OnboardingView: View {
    @State private var accessibility = PermissionCenter.hasAccessibility
    @State private var screenRecording = PermissionCenter.hasScreenRecording
    let onClose: () -> Void

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            PermissionRow(
                symbol: "accessibility",
                title: L10n.permAccessibilityTitle,
                detail: L10n.permAccessibilityDetail,
                granted: accessibility,
                kind: .accessibility
            )
            PermissionRow(
                symbol: "rectangle.dashed.badge.record",
                title: L10n.permScreenTitle,
                detail: L10n.permScreenDetail,
                granted: screenRecording,
                kind: .screenRecording
            )
            footer
        }
        .padding(28)
        .frame(width: 520)
        .background(Theme.paper)
        .onReceive(ticker) { _ in
            accessibility = PermissionCenter.hasAccessibility
            screenRecording = PermissionCenter.hasScreenRecording
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.onboardingTitle)
                .font(.system(size: 22, weight: .semibold, design: .serif))
            Text(L10n.onboardingSubtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.onboardingRelaunchHint)
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack {
                Button(L10n.onboardingRelaunch) { PermissionCenter.relaunch() }
                Spacer()
                Button(L10n.onboardingDone, action: onClose)
                    .keyboardShortcut(.defaultAction)
                    .tint(Theme.cinnabar)
            }
        }
    }
}

private struct PermissionRow: View {
    let symbol: String
    let title: String
    let detail: String
    let granted: Bool
    let kind: PermissionCenter.Kind

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 22))
                .frame(width: 30)
                .foregroundStyle(Theme.cinnabar)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title).font(.headline)
                    StatusPill(granted: granted)
                }
                Text(detail).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !granted { actions }
            }
        }
    }

    private var actions: some View {
        HStack {
            Button(L10n.permRequest) { PermissionCenter.request(kind) }
            Button(L10n.permOpenSettings) { PermissionCenter.openSettings(kind) }
        }
        .padding(.top, 2)
    }
}

private struct StatusPill: View {
    let granted: Bool

    var body: some View {
        Text(granted ? L10n.permGranted : L10n.permMissing)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Capsule().fill(granted ? Theme.jade.opacity(0.18) : Theme.cinnabar.opacity(0.15)))
            .foregroundStyle(granted ? Theme.jade : Theme.cinnabar)
    }
}
