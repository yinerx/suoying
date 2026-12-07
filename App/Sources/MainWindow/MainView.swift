import AppKit
import SwiftUI
import SwitcherCore

/// 主窗口根视图：左侧高透玻璃侧栏 + 右侧 App 主色渐变圆角面板。
struct MainView: View {
    @ObservedObject var model: MainModel
    @ObservedObject var context: MainContext
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(model: model, context: context, recorder: model.recorder)
                .frame(width: 232)
            panel
                .padding(.vertical, 8)
                .padding(.trailing, 8)
        }
        .background(WindowGlass().ignoresSafeArea())
        .ignoresSafeArea()
        .frame(minWidth: 960, minHeight: 640)
        .onAppear { model.reload() }
    }

    private var panel: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return ZStack {
            shape.fill(LinearGradient(
                colors: model.panelTint.gradientStops(dark: colorScheme == .dark),
                startPoint: .topLeading, endPoint: .bottomTrailing
            ))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: model.panelTint)
            PanelContent(model: model, context: context)
                .clipShape(shape)
        }
        .overlay(shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.35 : 0.08), lineWidth: contrast == .increased ? 1 : 0.5))
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.10), radius: 10, y: 2)
    }
}

/// 右侧面板里的内容：按页面切换。
private struct PanelContent: View {
    @ObservedObject var model: MainModel
    @ObservedObject var context: MainContext

    var body: some View {
        Group {
            switch model.page {
            case .overview: OverviewPage(model: model, context: context)
            case .stats:
                if let app = model.detailApp {
                    AppDetailPage(model: model, bundleID: app)
                } else {
                    StatsPage(model: model)
                }
            case .appearance: AppearancePage()
            case .behavior: BehaviorPage(context: context)
            case .privacy: PrivacyPage(model: model)
            case .permissions: PermissionsPage(context: context)
            case .about: AboutPage(context: context, cli: context.cli)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// 窗口整体的高透玻璃：透出后面的窗口与壁纸。
struct WindowGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

// MARK: - 侧栏

struct SidebarView: View {
    @ObservedObject var model: MainModel
    @ObservedObject var context: MainContext
    @ObservedObject var recorder: StatsRecorder
    @ObservedObject private var updates = UpdateBadge.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.top, 44)
                .padding(.bottom, 14)
            topTiles
            VStack(alignment: .leading, spacing: 2) {
                navRow(.overview)
                navRow(.stats)
                Text("设置")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, 14)
                    .padding(.bottom, 4)
                    .padding(.leading, 10)
                ForEach(MainPage.allCases.filter(\.isSetting)) { navRow($0) }
            }
            .padding(.top, 14)
            Spacer(minLength: 12)
            statusCard
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(L10n.appName).font(.system(size: 14, weight: .semibold))
                Text("\(AppVersion.short) · ⌘Tab 呼出")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 6)
    }

    @ViewBuilder
    private var topTiles: some View {
        let apps = Array((model.weekReport?.apps ?? []).prefix(4))
        if !apps.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("本周最常切到")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
                HStack(spacing: 6) {
                    ForEach(apps) { app in
                        AppTile(app: app) { model.openDetail(app.bundleID) }
                    }
                }
            }
        }
    }

    private func navRow(_ page: MainPage) -> some View {
        let selected = model.page == page
        return Button {
            model.page = page
            if page == .stats { model.detailApp = nil }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: page.symbol)
                    .font(.system(size: 13))
                    .frame(width: 18)
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
                Text(page.title).font(.system(size: 13, weight: selected ? .semibold : .regular))
                Spacer()
                if page == .about, updates.hasUpdate {
                    Text("新版本")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.cinnabar))
                }
                if page == .permissions, !PermissionCenter.allGranted {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Color.primary.opacity(0.10) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle()
                    .fill(model.paused ? Color.orange : (context.hotkeysFailed ? Color.red : Color.green))
                    .frame(width: 7, height: 7)
                Text(model.paused ? "统计已暂停" : (context.hotkeysFailed ? "热键未生效" : "梭影运行中"))
                    .font(.system(size: 12, weight: .semibold))
            }
            Text("今日已切换 \(recorder.todayCount.formatted()) 次")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
    }
}

/// 侧栏顶部的 App 方块：图标 + 本周次数，点开 App 详情。
private struct AppTile: View {
    let app: AppCount
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(nsImage: AppTintCache.shared.icon(for: app.bundleID))
                    .resizable()
                    .frame(width: 26, height: 26)
                Text(app.count.formatted())
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.07)))
        }
        .buttonStyle(.plain)
        .help("\(app.name) · 本周 \(app.count) 次")
        .accessibilityLabel("\(app.name)，本周 \(app.count) 次")
    }
}

/// 版本号。
enum AppVersion {
    static var short: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "–"
    }
}

/// 有可用更新时在侧栏「更新与关于」旁显示小标。
@MainActor
final class UpdateBadge: ObservableObject {
    static let shared = UpdateBadge()
    @Published var hasUpdate = false
    @Published var latestVersion: String?
}
