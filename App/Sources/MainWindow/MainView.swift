import AppKit
import SwiftUI
import SwitcherCore

/// 主窗口根视图：左侧 176pt 高透玻璃窄栏 + 右侧 App 主色渐变圆角面板，四周边距与中缝都是 10pt。
struct MainView: View {
    @ObservedObject var model: MainModel
    @ObservedObject var context: MainContext
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(model: model, context: context, recorder: model.recorder)
            panel
                .padding(.vertical, SidebarMetrics.inset)
                .padding(.trailing, SidebarMetrics.inset)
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
            case .stats:
                if let app = model.detailApp {
                    AppDetailPage(model: model, bundleID: app)
                } else {
                    StatsPage(model: model, context: context)
                }
            case .behavior: BehaviorPage(context: context)
            case .privacy: PrivacyPage(model: model, context: context)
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

/// 侧栏几何（极简窄栏）。左边距、侧栏到面板的中缝、面板的右边距与下边距都是 `inset`。
/// 红绿灯按钮用系统标准位置，叠在侧栏上方：侧栏内容不往右让，只是从按钮下方开始排。
enum SidebarMetrics {
    static let width: CGFloat = 176
    static let inset: CGFloat = 10
    static let rowHeight: CGFloat = 30
    /// 红绿灯下沿之外，Logo 行的顶部位置。
    static let brandTop: CGFloat = 46
}

struct SidebarView: View {
    @ObservedObject var model: MainModel
    @ObservedObject var context: MainContext
    @ObservedObject var recorder: StatsRecorder
    @ObservedObject private var updates = UpdateBadge.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand
                .padding(.top, SidebarMetrics.brandTop)
                .padding(.bottom, 14)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(MainPage.allCases) { navRow($0) }
            }
            Spacer(minLength: 12)
            SidebarStatusLine(model: model, context: context, recorder: recorder)
        }
        .padding(.leading, SidebarMetrics.inset)
        .padding(.trailing, SidebarMetrics.inset)
        .padding(.bottom, SidebarMetrics.inset + 2)
        .frame(width: SidebarMetrics.width)
    }

    private var brand: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 26, height: 26)
            Text(L10n.appName).font(.system(size: 14, weight: .semibold))
        }
        .padding(.leading, 10)
        .accessibilityElement(children: .combine)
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
                Spacer(minLength: 4)
                if page == .about, updates.hasUpdate {
                    Circle()
                        .fill(Theme.cinnabar)
                        .frame(width: 7, height: 7)
                        .accessibilityLabel("有新版本")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: SidebarMetrics.rowHeight)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Color.primary.opacity(0.10) : .clear)
            )
            .overlay(alignment: .leading) {
                if selected {
                    Capsule().fill(Theme.cinnabar).frame(width: 3, height: 16).padding(.leading, 3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(page == .about && updates.hasUpdate ? "有新版本 \(updates.latestVersion ?? "")" : page.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 侧栏底部一行：「运行中 · 今日 N」。暂停、缺权限、热键未生效时换成对应提示，点它去处理。
private struct SidebarStatusLine: View {
    @ObservedObject var model: MainModel
    @ObservedObject var context: MainContext
    @ObservedObject var recorder: StatsRecorder

    var body: some View {
        // 权限状态不会主动通知，隔几秒重读一次。
        TimelineView(.periodic(from: .now, by: 5)) { _ in
            let state = currentState
            Button {
                model.page = state.target
            } label: {
                HStack(spacing: 6) {
                    Circle().fill(state.color).frame(width: 7, height: 7)
                    Text("\(state.label) · 今日 \(recorder.todayCount.formatted())")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(state.help)
        }
    }

    private var currentState: (label: String, color: Color, target: MainPage, help: String) {
        if context.hotkeysFailed {
            return ("热键未生效", .red, .privacy, "热键监听没有启动，点这里查看权限")
        }
        if !PermissionCenter.allGranted {
            return ("需要权限", .orange, .privacy, "还缺少系统权限，点这里去授权")
        }
        if model.paused {
            return ("已暂停", .orange, .privacy, "统计已暂停，点这里到「隐私」继续记录")
        }
        return ("运行中", .green, .stats, "梭影正在运行，统计只存在这台 Mac 上")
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
