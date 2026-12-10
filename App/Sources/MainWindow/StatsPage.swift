import AppKit
import Charts
import SwiftUI
import SwitcherCore
import UniformTypeIdentifiers

/// 统计页工具栏：天/周/月、‹ 今天 ›、暂停记录、导出、命令行入口。
struct PeriodToolbar: View {
    @ObservedObject var model: MainModel
    var showsPause = true
    var exportApp: String?

    var body: some View {
        HStack(spacing: 8) {
            Picker("周期", selection: $model.periodKind) {
                Text("天").tag(StatsPeriod.Kind.day)
                Text("周").tag(StatsPeriod.Kind.week)
                Text("月").tag(StatsPeriod.Kind.month)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 132)
            HStack(spacing: 0) {
                Button { model.step(-1) } label: { Image(systemName: "chevron.left").frame(width: 22, height: 20) }
                    .keyboardShortcut(.leftArrow, modifiers: .command)
                    .help("上一\(unitName)（⌘←）")
                Button { model.goToToday() } label: {
                    Text(Formatters.relativePeriodName(model.period)).fixedSize().padding(.horizontal, 4)
                }
                .disabled(model.isCurrentPeriod)
                .help("回到今天")
                Button { model.step(1) } label: { Image(systemName: "chevron.right").frame(width: 22, height: 20) }
                    .keyboardShortcut(.rightArrow, modifiers: .command)
                    .disabled(!model.canGoForward)
                    .help("下一\(unitName)（⌘→）")
            }
            .buttonStyle(.borderless)
            .fixedSize()
            .padding(.horizontal, 4)
            .frame(height: 24)
            .background(Capsule().fill(Color.primary.opacity(0.06)))
            if showsPause {
                Button {
                    model.setPaused(!model.paused)
                } label: {
                    Label(model.paused ? "继续记录" : "暂停记录", systemImage: model.paused ? "play.fill" : "pause.fill")
                        .fixedSize()
                }
                .controlSize(.small)
                .fixedSize()
            }
            ExportMenu(model: model, appFilter: exportApp)
            Button { model.page = .about } label: { Text(">_").font(.system(size: 11, design: .monospaced)).fixedSize() }
                .controlSize(.small)
                .fixedSize()
                .help("命令行工具 suoying")
        }
    }

    private var unitName: String {
        switch model.periodKind {
        case .day: return "天"
        case .week: return "周"
        case .month: return "月"
        }
    }
}

/// 导出 CSV（UTF-8 带 BOM）：切换明细、切换汇总、停留时长。
struct ExportMenu: View {
    @ObservedObject var model: MainModel
    var appFilter: String?

    enum Kind {
        case detail, summary, dwell

        var suffix: String {
            switch self {
            case .detail: return "-明细"
            case .summary: return "-汇总"
            case .dwell: return "-停留时长"
            }
        }
    }

    var body: some View {
        Menu {
            Button("导出明细 CSV…") { export(.detail) }
            Button("导出汇总 CSV…") { export(.summary) }
                .disabled(appFilter != nil)
            Button("导出停留时长 CSV…") { export(.dwell) }
                .disabled(appFilter != nil)
        } label: {
            Label("导出", systemImage: "square.and.arrow.up")
        }
        .menuStyle(.button)
        .controlSize(.small)
        .fixedSize()
    }

    private func export(_ kind: Kind) {
        let period = model.period
        let base = "梭影切换统计-\(period.kind.rawValue)-\(StatsExport.dayString(period.start, calendar: period.calendar))"
        Task { @MainActor in
            guard let text = await csv(kind, period: period) else { return }
            CSVSaver.save(text, suggestedName: base + kind.suffix + ".csv")
        }
    }

    private func csv(_ kind: Kind, period: StatsPeriod) async -> String? {
        switch kind {
        case .detail: return await model.recorder.detailCSV(period: period, appFilter: appFilter)
        case .summary: return (await model.recorder.report(period: period)).map(StatsExport.summaryCSV)
        case .dwell: return await model.recorder.dwellCSV(period: period)
        }
    }
}

@MainActor
enum CSVSaver {
    /// 弹出保存面板写入文件。用户取消或写入失败时返回 false。
    @discardableResult
    static func save(_ text: String, suggestedName: String) -> Bool {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            try text.data(using: .utf8)?.write(to: url, options: .atomic)
            return true
        } catch {
            NSAlert(error: error).runModal()
            return false
        }
    }
}

/// 切换统计页：① 经常来回切换的 App（分方向）、② 每个 App 的停留时间、③ 单个 App 的一天切换。
/// 原则：只列事实，不替用户分类，不给建议，多用图少用文字。
struct StatsPage: View {
    @ObservedObject var model: MainModel
    @ObservedObject var context: MainContext

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: "切换统计", subtitle: subtitle) {
                    PeriodToolbar(model: model)
                }
                StatsBanners(model: model, context: context)
                if let data = model.breakdowns {
                    StatsCards(model: model, data: data)
                } else {
                    EmptyStatsView(text: model.recorder.isAvailable ? "正在读取…" : "统计数据库无法打开")
                }
            }
            .padding(20)
        }
        .modifier(PanelTokensModifier())
    }

    private var subtitle: String {
        "\(Formatters.periodTitle(model.period)) · \(Formatters.relativePeriodName(model.period)) · 所有方式的切换（含首次打开 App、App 内换窗口）"
    }
}

/// 热键失败、缺权限、已暂停三种提示条（状态正常时都不出现）。
private struct StatsBanners: View {
    @ObservedObject var model: MainModel
    @ObservedObject var context: MainContext

    var body: some View {
        if context.hotkeysFailed {
            AmberBanner(symbol: "exclamationmark.triangle.fill", text: L10n.menuHotkeyFailed,
                        actionTitle: "重新启动梭影") { PermissionCenter.relaunch() }
        }
        if !PermissionCenter.allGranted {
            AmberBanner(symbol: "lock.shield", text: "还缺少权限，⌘Tab 可能无法呼出或缩略图为空。",
                        actionTitle: "去授权") { model.page = .privacy }
        }
        if model.paused {
            AmberBanner(symbol: "pause.circle.fill", text: "统计已暂停：切换照常工作，只是不再记录次数与停留时长。",
                        actionTitle: "继续记录") { model.setPaused(false) }
        }
    }
}

private struct StatsCards: View {
    @ObservedObject var model: MainModel
    let data: StatsBreakdowns

    var body: some View {
        let colors = SeriesColors.colors(for: bundles)
        VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                PairGroupsCard(groups: data.pairGroups, period: model.period, colors: colors)
                DwellCard(apps: data.dwell, period: model.period, colors: colors) { model.openDetail($0) }
            }
            .fixedSize(horizontal: false, vertical: true)
            DaySwitchCard(model: model, day: data.day, colors: colors)
        }
    }

    /// 三张卡里出现的 App，去重后统一取色，同一个 App 在各卡里颜色一致。
    private var bundles: [String] {
        let all = data.dwell.map(\.bundleID)
            + data.pairGroups.flatMap { $0.rows.map(\.to.bundleID) }
            + data.day.apps.map(\.bundleID)
        var seen = Set<String>()
        return all.filter { seen.insert($0).inserted }
    }
}

// MARK: - ① 经常来回切换的 App

/// 每对 App 两行单向箭头：A → B、B → A 各自计数，不显示合计；同一个 App 内的窗口切换单独一行。按天 / 周 / 月汇总，跟随上方周期。
private struct PairGroupsCard: View {
    let groups: [PairGroup]
    let period: StatsPeriod
    let colors: [String: Color]
    @Environment(\.panelTokens) private var tokens

    var body: some View {
        Card("① 经常来回切换的 App", trailing: "\(Formatters.relativePeriodName(period)) · 按 天/周/月 跟随上方", fillsHeight: true) {
            if groups.isEmpty {
                EmptyStatsView(text: "这段时间还没有切换记录")
            } else {
                let maxCount = max(groups.map(\.maxCount).max() ?? 1, 1)
                VStack(spacing: 7) {
                    ForEach(groups) { group in
                        groupBox(group, maxCount: maxCount)
                    }
                }
            }
        }
    }

    private func groupBox(_ group: PairGroup, maxCount: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return VStack(spacing: 5) {
            ForEach(group.rows) { pair in
                DirectedPairLine(pair: pair, maxCount: maxCount, color: colors[pair.to.bundleID] ?? SeriesColors.other)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(shape.fill(tokens.groupFill))
        .overlay(shape.strokeBorder(tokens.groupStroke, lineWidth: 0.75))
    }
}

/// 一行：来源图标与名称 → 目标图标与名称、细条（目标 App 的主色）、次数。
/// 同一个 App 内的窗口切换（a → a）写成「Chrome ↻ App 内切换窗口」，单独一组。
private struct DirectedPairLine: View {
    let pair: DirectedPair
    let maxCount: Int
    let color: Color

    private var isSameApp: Bool { pair.from == pair.to }

    var body: some View {
        HStack(spacing: 7) {
            AppNameLabel(bundleID: pair.from.bundleID, name: pair.from.name)
                .frame(width: 92, alignment: .leading)
            Image(systemName: isSameApp ? "arrow.triangle.2.circlepath" : "arrow.right")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.tertiary)
            target.frame(width: 92, alignment: .leading)
            ProportionBar(fraction: Double(pair.count) / Double(maxCount), color: color)
            CountText(value: pair.count.formatted(), unit: "次", width: 36)
        }
        .frame(height: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder private var target: some View {
        if isSameApp {
            Text("App 内切换窗口").font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
        } else {
            AppNameLabel(bundleID: pair.to.bundleID, name: pair.to.name)
        }
    }

    private var accessibilityText: String {
        isSameApp
            ? "在 \(pair.from.name) 内切换窗口，\(pair.count) 次"
            : "从 \(pair.from.name) 切到 \(pair.to.name)，\(pair.count) 次"
    }
}

/// 小图标 + App 名称。
private struct AppNameLabel: View {
    let bundleID: String
    let name: String
    var iconSize: CGFloat = 16

    var body: some View {
        HStack(spacing: 5) {
            AppIconView(bundleID: bundleID, size: iconSize)
            Text(name).font(.system(size: 12)).lineLimit(1).truncationMode(.tail)
        }
    }
}

/// 右对齐的数字 + 小号单位。
private struct CountText: View {
    let value: String
    var unit: String?
    var width: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value)
                .font(.system(size: 12.5, weight: .bold))
                .monospacedDigit()
                .frame(minWidth: width, alignment: .trailing)
            if let unit {
                Text(unit).font(.system(size: 10.5)).foregroundStyle(.tertiary)
            }
        }
        .fixedSize()
    }
}

// MARK: - ② 每个 App 的停留时间

/// 每个 App 一行，按停留时长从长到短。不分长中短，不给建议。
/// 与 ①、③ 一样包括所有切到前台的方式（见 `DwellTracker`）。
private struct DwellCard: View {
    let apps: [AppDwell]
    let period: StatsPeriod
    let colors: [String: Color]
    /// 点一行打开这个 App 的详情页。
    let openDetail: (String) -> Void
    @State private var expanded = false

    private static let collapsedCount = 8
    private static let scopeNote = "包括所有切到前台的方式。锁屏、显示器休眠、系统睡眠、暂停记录期间不计；键鼠无操作满 5 分钟不计，但前台 App 阻止显示器休眠（如正在播放视频）时照常计。"

    var body: some View {
        Card("② 每个 App 的停留时间", trailing: "\(Formatters.relativePeriodName(period)) · 按停留时长排序", fillsHeight: true) {
            if apps.isEmpty {
                EmptyStatsView(text: "这段时间还没有停留时长记录。\n停留时长从这一版开始记录，之前的时间无法补算。")
            } else {
                list
            }
            Spacer(minLength: 0)
            Text(Self.scopeNote)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var list: some View {
        let shown = expanded ? apps : Array(apps.prefix(Self.collapsedCount))
        let longest = max(apps.first?.milliseconds ?? 1, 1)
        return VStack(spacing: 6) {
            ForEach(shown) { app in
                OpenDetailRow(action: { openDetail(app.bundleID) }) {
                    DwellLine(app: app, fraction: Double(app.milliseconds) / Double(longest),
                              color: colors[app.bundleID] ?? SeriesColors.other)
                }
            }
            if apps.count > Self.collapsedCount {
                MoreToggle(expanded: $expanded, hiddenCount: apps.count - Self.collapsedCount)
            }
        }
    }
}

/// 一行：图标、名称、细条、「X 小时 Y 分」。
private struct DwellLine: View {
    let app: AppDwell
    let fraction: Double
    let color: Color

    var body: some View {
        let duration = DwellFormat.text(milliseconds: app.milliseconds)
        HStack(spacing: 10) {
            AppNameLabel(bundleID: app.bundleID, name: app.name, iconSize: 18)
                .frame(width: 104, alignment: .leading)
            ProportionBar(fraction: fraction, color: color)
            CountText(value: duration, width: 86)
        }
        .frame(height: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(app.name)，在前台 \(duration)")
    }
}

/// 可以点开 App 详情的一行：悬停时浅底，点击进入详情页。
private struct OpenDetailRow<Content: View>: View {
    let action: () -> Void
    let content: Content
    @State private var hovering = false

    init(action: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.action = action
        self.content = content()
    }

    var body: some View {
        Button(action: action) {
            content
                .padding(.horizontal, 4)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(hovering ? 0.05 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("查看 App 详情")
        .accessibilityHint("打开 App 详情")
    }
}

/// 「其他 N 个 App」展开 / 收起。
private struct MoreToggle: View {
    @Binding var expanded: Bool
    let hiddenCount: Int

    var body: some View {
        Button {
            withAnimation { expanded.toggle() }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                Text(expanded ? "收起" : "其他 \(hiddenCount) 个 App")
                Spacer()
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - ③ 单个 App 的一天切换

/// 选一个 App 和一天，按小时（0 至 23 点）显示切到它的次数。日期默认今天，不跟随上方周期。
/// 口径：所有切到它的次数，含同一个 App 内的窗口切换（见 `DaySwitches`）。
private struct DaySwitchCard: View {
    @ObservedObject var model: MainModel
    let day: DaySwitches
    let colors: [String: Color]
    @Environment(\.panelTokens) private var tokens

    var body: some View {
        Card {
            header
            if let bundle = day.bundleID {
                HourBarChart(hours: day.hours, color: colors[bundle] ?? tokens.accent, appName: name(bundle))
                    .frame(height: 210)
                    .padding(.top, 6)
            } else {
                EmptyStatsView(text: "这一天还没有切换记录")
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("③ 单个 App 的一天切换").font(.system(size: 13.5, weight: .bold))
            DayAppPicker(model: model, day: day)
            DayDateButton(model: model)
            if let bundle = day.bundleID {
                Button("App 详情") { model.openDetail(bundle) }
                    .controlSize(.small)
                .help("查看 \(name(bundle)) 的 App 详情")
            }
            Spacer(minLength: 8)
            if let bundle = day.bundleID {
                Text("每小时切到 \(name(bundle)) 的次数 · 当天共 \(day.total.formatted()) 次")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
    }

    private func name(_ bundle: String) -> String {
        day.apps.first { $0.bundleID == bundle }?.name ?? model.name(for: bundle)
    }
}

/// App 选择器：候选项是当天有记录的 App（按当天次数从多到少）。
private struct DayAppPicker: View {
    @ObservedObject var model: MainModel
    let day: DaySwitches

    var body: some View {
        Menu {
            ForEach(day.apps) { app in
                Button("\(app.name)（\(app.count.formatted()) 次）") { model.switchApp = app.bundleID }
            }
        } label: {
            if let bundle = day.bundleID {
                Label { Text(currentName) } icon: { Image(nsImage: SmallIcon.image(for: bundle)) }
            } else {
                Text("无记录")
            }
        }
        .menuStyle(.button)
        .controlSize(.small)
        .fixedSize()
        .disabled(day.apps.isEmpty)
        .help("选择 App（候选项是这一天有切换记录的 App）")
    }

    private var currentName: String {
        day.apps.first { $0.bundleID == day.bundleID }?.name ?? ""
    }
}

/// 日期按钮：「12月9日 周三」，点开是日历。
private struct DayDateButton: View {
    @ObservedObject var model: MainModel
    @State private var showing = false

    var body: some View {
        Button {
            showing.toggle()
        } label: {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
            .fixedSize()
        }
        .controlSize(.small)
        .help("选择日期（默认今天，不跟随上方的周期）")
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            VStack(spacing: 8) {
                DatePicker("日期", selection: $model.switchDay, in: ...Date(), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .environment(\.calendar, model.calendar)
                Button("今天") { model.switchDay = Date() }
                    .controlSize(.small)
            }
            .padding(12)
        }
    }

    private var title: String {
        "\(Formatters.monthDay(model.switchDay, calendar: model.calendar)) \(Formatters.weekday(model.switchDay, calendar: model.calendar))"
    }
}

/// 菜单按钮里用的 16pt 图标副本（不改缓存里的原图尺寸）。
@MainActor
enum SmallIcon {
    private static var cache: [String: NSImage] = [:]

    static func image(for bundleID: String) -> NSImage {
        if let cached = cache[bundleID] { return cached }
        let copy = (AppTintCache.shared.icon(for: bundleID).copy() as? NSImage) ?? NSImage()
        copy.size = NSSize(width: 16, height: 16)
        cache[bundleID] = copy
        return copy
    }
}

/// ③ 的 24 根柱子：横轴 0 至 23 点（刻度 0/3/6/…/21），柱顶标次数，为 0 的不标。
private struct HourBarChart: View {
    let hours: [Int]
    let color: Color
    let appName: String
    @Environment(\.panelTokens) private var tokens

    private static let labels = (0..<24).map { String($0) }

    var body: some View {
        Chart {
            ForEach(Array(hours.enumerated()), id: \.offset) { item in barMark(item.offset, item.element) }
        }
        .chartXScale(domain: Self.labels)
        .chartXAxis {
            AxisMarks(values: Self.labels) { value in
                AxisValueLabel { tickLabel(value.as(String.self) ?? "") }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3])).foregroundStyle(tokens.track)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("每小时切到 \(appName) 的次数")
        .accessibilityValue(summary)
    }

    private func barMark(_ hour: Int, _ count: Int) -> some ChartContent {
        BarMark(x: .value("小时", Self.labels[hour]), y: .value("次数", count), width: .ratio(0.62))
            .foregroundStyle(color)
            .cornerRadius(3)
            .annotation(position: .top, spacing: 3) {
                if count > 0 {
                    Text("\(count)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(color)
                }
            }
    }

    private func tickLabel(_ text: String) -> some View {
        let shown = (Int(text) ?? 1) % 3 == 0
        return Text(shown ? text : "").font(.system(size: 10)).foregroundStyle(.tertiary)
    }

    /// 读屏用：只念有切换的小时。
    private var summary: String {
        hours.enumerated().filter { $0.element > 0 }.map { "\($0.offset) 点 \($0.element) 次" }.joined(separator: "，")
    }
}
