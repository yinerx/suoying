import AppKit
import SwiftUI
import SwitcherCore

/// 设置页统一的外壳：标题 + 分组表单，表单底色透明，叠在面板渐变上用卡片承托。
struct SettingsPage<Content: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: title, subtitle: subtitle)
                content
            }
            .padding(20)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .modifier(PanelTokensModifier())
    }
}

/// 卡片里一行设置：标题、说明、右侧控件。
struct SettingRow<Control: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                if let detail {
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 16)
            control
        }
        .padding(.vertical, 3)
    }
}

// MARK: - 外观

/// 小节标题：设置页里把一页分成几块。
struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.tertiary)
            .padding(.top, 8)
            .padding(.leading, 2)
            .accessibilityAddTraits(.isHeader)
    }
}

/// 外观：并入「行为」页下半部分。
struct AppearanceSection: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            SectionTitle("外观")
            Card("切换面板预览") {
                PanelPreview()
                    .frame(height: 190)
                    .frame(maxWidth: .infinity)
            }
            Card("跟随系统设置") {
                VStack(spacing: 6) {
                    SettingRow(title: "外观", detail: "浅色、深色或自动，在「系统设置 › 外观」里修改") {
                        Text(scheme == .dark ? "深色" : "浅色").foregroundStyle(.secondary)
                    }
                    Divider()
                    SettingRow(title: "减少透明度", detail: "开启后玻璃更磨砂，未选中的窗口不再变淡") {
                        Text(reduceTransparency ? "已开启" : "未开启").foregroundStyle(.secondary)
                    }
                    Divider()
                    SettingRow(title: "增强对比度", detail: "开启后描边与次级文字加深") {
                        Text(contrast == .increased ? "已开启" : "未开启").foregroundStyle(.secondary)
                    }
                    Divider()
                    SettingRow(title: "减少动态效果", detail: "开启后选中项与面板出现不再有弹性动画") {
                        Text(reduceMotion ? "已开启" : "未开启").foregroundStyle(.secondary)
                    }
                    HStack {
                        Spacer()
                        Button("打开辅助功能显示设置…") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?Display")!)
                        }
                        .controlSize(.small)
                    }
                }
            }
            Card("主窗口底色") {
                Text("右侧面板的底色取自 App 图标的主色：统计页用本周切换最多的 App，App 详情用该 App；没有数据时用中性灰。")
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// 外观页里的静态面板示意：玻璃托盘 + 三张卡片，选中项有玻璃光晕。
private struct PanelPreview: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.42, green: 0.55, blue: 0.78), Color(red: 0.85, green: 0.55, blue: 0.45)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            GlassEffectContainer {
                HStack(spacing: 14) {
                    ForEach(0..<3, id: \.self) { index in
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.white.opacity(scheme == .dark ? 0.16 : 0.55))
                                .frame(width: 110, height: 70)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color.primary.opacity(0.35))
                                .frame(width: 60, height: 5)
                        }
                        .padding(8)
                        .background {
                            if index == 1 {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(.clear)
                                    .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                    }
                }
                .padding(18)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
        .accessibilityLabel("液态玻璃切换面板示意")
    }
}

// MARK: - 切换行为

struct BehaviorPage: View {
    @ObservedObject var context: MainContext
    @ObservedObject private var launchAtLogin = LaunchAtLogin.shared
    @State private var includeMinimized = Preferences.includeMinimized
    @State private var includeHidden = Preferences.includeHiddenApps
    @State private var sameApp = Preferences.sameAppHotkeyEnabled

    var body: some View {
        SettingsPage(title: "切换行为与外观", subtitle: "开关与菜单栏菜单里是同一份设置") {
            SectionTitle("切换")
            Card("列出哪些窗口") {
                VStack(spacing: 6) {
                    SettingRow(title: L10n.menuIncludeMinimized, detail: "已最小化到程序坞的窗口也出现在面板里，缩略图降饱和显示") {
                        Toggle("", isOn: $includeMinimized).paperSwitch()
                    }
                    Divider()
                    SettingRow(title: L10n.menuIncludeHidden, detail: "按 ⌘H 隐藏的 App，它的窗口仍然可以切到") {
                        Toggle("", isOn: $includeHidden).paperSwitch()
                    }
                }
            }
            Card("快捷键") {
                VStack(spacing: 6) {
                    SettingRow(title: "切换窗口", detail: "按住 ⌘ 连按 Tab 向后，加 ⇧ 向前，松开 ⌘ 切过去；Esc 取消") {
                        KeyCaps(keys: ["⌘", "Tab"])
                    }
                    Divider()
                    SettingRow(title: "反向切换", detail: nil) { KeyCaps(keys: ["⌘", "⇧", "Tab"]) }
                    Divider()
                    SettingRow(title: L10n.menuSameAppHotkey, detail: "开启后接管系统原生的 ⌘`，只在前台 App 的窗口之间切换") {
                        Toggle("", isOn: $sameApp).paperSwitch()
                    }
                }
            }
            Card("启动") {
                VStack(alignment: .leading, spacing: 8) {
                    SettingRow(title: L10n.menuLaunchAtLogin, detail: L10n.launchAtLoginDetail) {
                        Toggle(
                            "",
                            isOn: Binding(
                                get: { launchAtLogin.isEnabled },
                                set: { launchAtLogin.setEnabled($0) }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                    if launchAtLogin.needsApproval {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.orange)
                            Text(L10n.launchAtLoginRequiresApproval)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Button(L10n.launchAtLoginOpenSettings) {
                                launchAtLogin.openSystemSettings()
                            }
                            .controlSize(.small)
                        }
                    }
                    if let error = launchAtLogin.lastError {
                        HStack(spacing: 8) {
                            Text("\(error) \(L10n.launchAtLoginErrorHint)")
                                .font(.system(size: 11))
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Button(L10n.launchAtLoginOpenSettings) {
                                launchAtLogin.openSystemSettings()
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
            AppearanceSection()
        }
        .onAppear { launchAtLogin.refresh() }
        .onChange(of: includeMinimized) { _, value in Preferences.includeMinimized = value }
        .onChange(of: includeHidden) { _, value in Preferences.includeHiddenApps = value }
        .onChange(of: sameApp) { _, value in
            Preferences.sameAppHotkeyEnabled = value
            context.sameAppHotkeyChanged(value)
        }
        .onReceive(NotificationCenter.default.publisher(for: Preferences.didChange)) { _ in
            includeMinimized = Preferences.includeMinimized
            includeHidden = Preferences.includeHiddenApps
            sameApp = Preferences.sameAppHotkeyEnabled
        }
    }
}

struct KeyCaps: View {
    let keys: [String]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(keys, id: \.self) { key in
                Text(key)
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 6)
                    .frame(minWidth: 22, minHeight: 20)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5))
            }
        }
        .accessibilityLabel(keys.joined(separator: " "))
    }
}

// MARK: - 数据与隐私

struct PrivacyPage: View {
    @ObservedObject var model: MainModel
    @ObservedObject var context: MainContext
    @State private var excluded = Preferences.statsExcludedBundles
    @State private var retention = Preferences.statsRetentionMonths
    @State private var clearBefore = Calendar.current.date(byAdding: .month, value: -3, to: Date()) ?? Date()
    @State private var confirmClearAll = false
    @State private var confirmClearBefore = false

    var body: some View {
        SettingsPage(title: "权限与数据", subtitle: "梭影需要两项系统权限；统计只存在这台 Mac 上，不联网、不上传") {
            PermissionSection(context: context)
            SectionTitle("统计数据")
            if model.paused {
                AmberBanner(symbol: "pause.circle.fill", text: "统计已暂停：切换照常工作，只是不再记录次数。")
            }
            Card("记录") {
                VStack(spacing: 6) {
                    SettingRow(title: "暂停记录", detail: "只停统计，不影响切换本身") {
                        Toggle("", isOn: Binding(get: { model.paused }, set: { model.setPaused($0) }))
                            .paperSwitch()
                    }
                    Divider()
                    Text("记录：每次前台 App 的切换（任何方式：梭影、系统 ⌘Tab、Dock、点击窗口、Raycast 之类的快捷键，首次打开 App 并到前台也算一次），以及同一个 App 内的窗口切换（记为 A → A；不经梭影的靠辅助功能权限读焦点窗口变化，新建、关闭、最小化窗口和弹出的对话框不算），存目标与来源 App 的 bundle id 和名称、精确到小时的时间，经梭影的切换另记触发与确认方式；每个 App 在前台的停留时长与切入次数（按小时汇总）。停留时长在锁屏、显示器休眠、系统睡眠、暂停记录期间不计；键鼠无操作满 5 分钟不计，但前台 App 阻止显示器休眠（如正在播放视频）时照常计。不记录：窗口标题、网址、窗口内容。")
                        .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack {
                        Text(model.recorder.databaseURL.path(percentEncoded: false))
                            .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                            .textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("在 Finder 中显示") {
                            NSWorkspace.shared.activateFileViewerSelecting([model.recorder.databaseURL])
                        }
                        .controlSize(.small)
                    }
                    if let range = model.recordedRange {
                        Text("已有记录：\(dayText(range.first)) 至 \(dayText(range.last))")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            Card("排除的 App", trailing: "既不记为目标，也不记为来源") {
                VStack(alignment: .leading, spacing: 6) {
                    if excluded.isEmpty {
                        Text("没有排除任何 App。可以把 1Password、钥匙串访问这类 App 加进来。")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    ForEach(excluded, id: \.self) { bundle in
                        HStack(spacing: 8) {
                            AppIconView(bundleID: bundle, size: 18)
                            Text(model.name(for: bundle)).font(.system(size: 12))
                            Text(bundle).font(.system(size: 10)).foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                excluded.removeAll { $0 == bundle }
                            } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .help("不再排除")
                        }
                    }
                    Menu("添加 App…") {
                        ForEach(candidates, id: \.bundle) { candidate in
                            Button(candidate.name) { excluded.append(candidate.bundle) }
                        }
                    }
                    .menuStyle(.button)
                    .controlSize(.small)
                    .fixedSize()
                }
            }
            Card("保留与导出") {
                VStack(spacing: 6) {
                    SettingRow(title: "保留时长", detail: "超出时长的按小时汇总数据（切换次数与停留时长）会在启动时和每天清理") {
                        Picker("", selection: $retention) {
                            Text("永久").tag(0)
                            Text("3 个月").tag(3)
                            Text("6 个月").tag(6)
                            Text("1 年").tag(12)
                        }
                        .labelsHidden()
                        .frame(width: 110)
                    }
                    Divider()
                    SettingRow(title: "导出 CSV", detail: "当前周期（\(Formatters.periodTitle(model.period))），UTF-8 带 BOM，Excel 打开中文不乱码") {
                        ExportMenu(model: model)
                    }
                }
            }
            Card("清除数据") {
                VStack(spacing: 6) {
                    SettingRow(title: "清除全部统计", detail: "不可撤销") {
                        Button("清除全部…", role: .destructive) { confirmClearAll = true }
                            .foregroundStyle(.red)
                    }
                    Divider()
                    SettingRow(title: "清除某天之前的统计", detail: nil) {
                        HStack {
                            DatePicker("", selection: $clearBefore, displayedComponents: .date).labelsHidden()
                            Button("清除…", role: .destructive) { confirmClearBefore = true }
                                .foregroundStyle(.red)
                        }
                    }
                }
            }
        }
        .onChange(of: excluded) { _, value in Preferences.statsExcludedBundles = value }
        .onChange(of: retention) { _, value in Preferences.statsRetentionMonths = value }
        .alert("清除全部切换统计？", isPresented: $confirmClearAll) {
            Button("先导出明细…") { exportAllThen() }
            Button("清除", role: .destructive) { Task { await model.recorder.clearAll() } }
            Button("取消", role: .cancel) {}
        } message: {
            Text("数据库里的全部统计（切换次数与停留时长）都会删除，无法恢复。")
        }
        .alert("清除 \(Formatters.monthDay(clearBefore, calendar: model.calendar)) 之前的统计？", isPresented: $confirmClearBefore) {
            Button("先导出明细…") { exportAllThen() }
            Button("清除", role: .destructive) { Task { await model.recorder.clear(before: clearBefore) } }
            Button("取消", role: .cancel) {}
        } message: {
            Text("这一天之前的统计会删除，无法恢复。")
        }
    }

    private var candidates: [(bundle: String, name: String)] {
        var seen = Set(excluded)
        var result: [(String, String)] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let bundle = app.bundleIdentifier, !seen.contains(bundle) else { continue }
            seen.insert(bundle)
            result.append((bundle, app.localizedName ?? bundle))
        }
        for app in model.report?.apps ?? [] where !seen.contains(app.bundleID) {
            seen.insert(app.bundleID)
            result.append((app.bundleID, app.name))
        }
        return result.sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }.map { (bundle: $0.0, name: $0.1) }
    }

    private func dayText(_ key: Int) -> String {
        String(format: "%04d-%02d-%02d", key / 10000, (key / 100) % 100, key % 100)
    }

    /// 「先导出」：依次导出全部记录的切换明细与停留时长（两个文件），保存后不自动清除，由用户再点一次清除。
    private func exportAllThen() {
        Task { @MainActor in
            guard let detail = await model.recorder.allDetailCSV(),
                  CSVSaver.save(detail, suggestedName: "梭影切换统计-全部明细.csv"),
                  let dwell = await model.recorder.dwellCSV(period: nil) else { return }
            CSVSaver.save(dwell, suggestedName: "梭影切换统计-全部停留时长.csv")
        }
    }
}

// MARK: - 权限

/// 系统权限：并入「隐私」页上半部分。
struct PermissionSection: View {
    @ObservedObject var context: MainContext
    @StateObject private var monitor = PermissionMonitor()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("系统权限")
            Card {
                VStack(spacing: 10) {
                    permissionRow(
                        kind: .accessibility, granted: monitor.accessibility, title: "辅助功能",
                        detail: "读取窗口列表、接管 ⌘Tab，并把选中的窗口切到最前。没有它快捷键不会生效。"
                    )
                    Divider()
                    permissionRow(
                        kind: .screenRecording, granted: monitor.screenRecording, title: "屏幕录制",
                        detail: "截取窗口缩略图用于面板预览，画面不保存、不上传。没有它只显示 App 图标。"
                    )
                }
            }
            Card("授权之后") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("在系统设置里勾选后，屏幕录制（有时也包括辅助功能）需要重新启动梭影才生效。重新构建或更新后签名变化时，系统可能要求重新勾选。")
                        .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("重新启动梭影") { PermissionCenter.relaunch() }
                }
            }
        }
        .onAppear {
            monitor.onAccessibilityChanged = { _ in context.permissionsChanged() }
            monitor.start()
        }
        .onDisappear { monitor.stop() }
    }

    private func permissionRow(kind: PermissionCenter.Kind, granted: Bool, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(granted ? .green : .orange)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(title) · \(granted ? "已授权" : "未授权")").font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !granted {
                Button("请求授权") { PermissionCenter.request(kind) }.controlSize(.small)
            }
            Button("打开系统设置") { PermissionCenter.openSettings(kind) }.controlSize(.small)
        }
    }
}

// MARK: - 更新与关于

struct AboutPage: View {
    @ObservedObject var context: MainContext
    @ObservedObject var cli: CLIInstaller
    @ObservedObject private var updates = UpdateBadge.shared
    @State private var autoCheck = Preferences.automaticallyCheckForUpdates
    @State private var copied = false

    var body: some View {
        SettingsPage(title: "更新与关于") {
            Card {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("梭影").font(.system(size: 17, weight: .bold))
                        HStack(spacing: 8) {
                            Text("版本 \(AppVersion.short)（\(AppVersion.build)）").font(.system(size: 12)).foregroundStyle(.secondary)
                            if updates.hasUpdate { NewVersionPill(version: updates.latestVersion) }
                        }
                        Text("macOS 窗口切换器 · ⌘Tab / ⌘` · 数据只在本机").font(.system(size: 11)).foregroundStyle(.tertiary)
                    }
                    Spacer()
                    UpdateButtonColumn(context: context, hasUpdate: updates.hasUpdate, latestVersion: updates.latestVersion)
                }
                Divider()
                SettingRow(title: L10n.menuAutoCheckUpdates, detail: "每天检查一次 GitHub 上的发布，只发送版本号，不发送统计数据") {
                    Toggle("", isOn: $autoCheck).paperSwitch()
                }
            }
            CLICard(cli: cli, copied: $copied)
        }
        .onChange(of: autoCheck) { _, value in Preferences.automaticallyCheckForUpdates = value }
        .onAppear {
            cli.refresh()
            context.lastUpdateCheck = Preferences.lastUpdateCheck
        }
    }
}

/// 有新版本时版本号旁的朱砂小胶囊（与侧栏「关于」旁的红点同时出现）。
private struct NewVersionPill: View {
    let version: String?

    var body: some View {
        Text(version.map { "有新版本 \($0)" } ?? "有新版本")
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(Theme.cinnabar)
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Capsule().fill(Theme.cinnabar.opacity(0.10)))
            .overlay(Capsule().strokeBorder(Theme.cinnabar.opacity(0.28), lineWidth: 0.75))
    }
}

/// 检查更新按钮与「上次检查」。有新版本时按钮是朱砂实底「安装新版本 X…」，点了走现有的检查更新流程（弹出新版说明与安装）。
private struct UpdateButtonColumn: View {
    @ObservedObject var context: MainContext
    let hasUpdate: Bool
    let latestVersion: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if hasUpdate {
                Button("安装新版本 \(latestVersion ?? "")…") { context.checkForUpdates() }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.cinnabar)
            } else {
                Button("检查更新…") { context.checkForUpdates() }
            }
            Text(lastCheckText).font(.system(size: 11)).foregroundStyle(.tertiary)
        }
    }

    private var lastCheckText: String {
        context.lastUpdateCheck.map { "上次检查：\($0.formatted(date: .abbreviated, time: .shortened))" } ?? "还没有检查过"
    }
}

private struct CLICard: View {
    @ObservedObject var cli: CLIInstaller
    @Binding var copied: Bool

    var body: some View {
        Card("命令行工具 suoying", trailing: "给终端与 Agent 只读查询切换统计") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "terminal").font(.system(size: 18)).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(statusTitle).font(.system(size: 13, weight: .semibold))
                        Text(statusDetail).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                            .textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                    }
                    Spacer()
                    actions
                }
                notes
                examplesBlock
                footer
            }
        }
    }

    @ViewBuilder private var actions: some View {
        switch cli.state {
        case .installed:
            Button("重新链接") { cli.install() }.controlSize(.small)
            Button("卸载") { cli.uninstall() }.controlSize(.small)
        case .stale:
            Button("更新链接") { cli.install() }.controlSize(.small)
            Button("卸载") { cli.uninstall() }.controlSize(.small)
        case .notInstalled:
            Button("安装命令行工具") { cli.install() }
                .buttonStyle(.borderedProminent).tint(Theme.cinnabar).disabled(!cli.helperExists)
        case .occupied:
            EmptyView()
        }
    }

    /// 出错说明；已安装但 ~/.local/bin 不在 PATH 时的提示。
    @ViewBuilder private var notes: some View {
        if let error = cli.lastError {
            Text(error).font(.system(size: 11)).foregroundStyle(.red)
        }
        if case .installed = cli.state, !cli.linkDirectoryInPath {
            Text("如果终端里找不到 suoying，把 ~/.local/bin 加进 PATH：echo 'export PATH=\"$HOME/.local/bin:$PATH\"' >> ~/.zshrc")
                .font(.system(size: 11)).foregroundStyle(.secondary).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 深色终端样式的示例命令。
    private var examplesBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Self.examples, id: \.self) { line in
                Text(line).font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(line.hasPrefix("#") ? 0.50 : 0.90))
                    .textSelection(.enabled)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(red: 0.11, green: 0.12, blue: 0.14)))
    }

    private var footer: some View {
        HStack {
            Text("非终端调用（管道、Agent）默认输出 JSON；退出码 0 成功，2 参数错误，3 无数据库，4 找不到 --app。")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(copied ? "已复制" : "复制给 Agent 的说明") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(CLIInstaller.agentPrompt, forType: .string)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
            }
            .controlSize(.small)
        }
    }

    static let examples = [
        "# 本周 Top 5 App（终端里是表格，管道里是 JSON）",
        "suoying stats --period week --top 5",
        "suoying stats --period day --by hour --json",
        "suoying stats export --format csv --period month --output ~/Desktop/switches.csv",
        "suoying apps --period week",
        "suoying status",
    ]

    private var statusTitle: String {
        switch cli.state {
        case .installed: return "已安装"
        case .stale: return "已安装，但链接指向另一份梭影"
        case .notInstalled: return cli.helperExists ? "未安装" : "这份构建里没有命令行工具"
        case .occupied: return "~/.local/bin/suoying 已被其他文件占用"
        }
    }

    private var statusDetail: String {
        switch cli.state {
        case .installed(let link): return "\(link) → \(cli.helperURL.path)"
        case .stale(let link, let target): return "\(link) → \(target)"
        case .notInstalled: return "将在 \(cli.linkURL.path) 建立符号链接，不需要管理员权限"
        case .occupied(let path): return path
        }
    }
}
