import AppKit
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

/// 导出 CSV：明细与汇总两个文件（UTF-8 带 BOM）。
struct ExportMenu: View {
    @ObservedObject var model: MainModel
    var appFilter: String?

    var body: some View {
        Menu {
            Button("导出明细 CSV…") { export(detail: true) }
            Button("导出汇总 CSV…") { export(detail: false) }
                .disabled(appFilter != nil)
        } label: {
            Label("导出", systemImage: "square.and.arrow.up")
        }
        .menuStyle(.button)
        .controlSize(.small)
        .fixedSize()
    }

    private func export(detail: Bool) {
        let period = model.period
        let base = "梭影切换统计-\(period.kind.rawValue)-\(StatsExport.dayString(period.start, calendar: period.calendar))"
        Task { @MainActor in
            let text: String?
            if detail {
                text = await model.recorder.detailCSV(period: period, appFilter: appFilter)
            } else {
                text = (await model.recorder.report(period: period)).map(StatsExport.summaryCSV)
            }
            guard let text else { return }
            CSVSaver.save(text, suggestedName: base + (detail ? "-明细" : "-汇总") + ".csv")
        }
    }
}

@MainActor
enum CSVSaver {
    static func save(_ text: String, suggestedName: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try text.data(using: .utf8)?.write(to: url, options: .atomic)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

/// 切换统计页。
struct StatsPage: View {
    @ObservedObject var model: MainModel
    @ObservedObject var context: MainContext

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: "切换统计", subtitle: subtitle) {
                    PeriodToolbar(model: model)
                }
                if context.hotkeysFailed {
                    AmberBanner(symbol: "exclamationmark.triangle.fill", text: L10n.menuHotkeyFailed,
                                actionTitle: "重新启动梭影") { PermissionCenter.relaunch() }
                }
                if !PermissionCenter.allGranted {
                    AmberBanner(symbol: "lock.shield", text: "还缺少权限，⌘Tab 可能无法呼出或缩略图为空。",
                                actionTitle: "去授权") { model.page = .privacy }
                }
                if model.paused {
                    AmberBanner(symbol: "pause.circle.fill", text: "统计已暂停：切换照常工作，只是不再记录次数。",
                                actionTitle: "继续记录") { model.setPaused(false) }
                }
                if let report = model.report {
                    StatsBody(model: model, report: report)
                } else {
                    EmptyStatsView(text: model.recorder.isAvailable ? "正在读取…" : "统计数据库无法打开")
                }
            }
            .padding(20)
        }
        .modifier(PanelTokensModifier())
    }

    private var subtitle: String {
        "\(Formatters.periodTitle(model.period)) · \(Formatters.relativePeriodName(model.period)) · 通过梭影完成的切换"
    }
}

private struct StatsBody: View {
    @ObservedObject var model: MainModel
    let report: StatsReport

    var body: some View {
        let series = Array(report.apps.prefix(6).map(\.bundleID))
        let colors = SeriesColors.colors(for: report.apps.prefix(12).map(\.bundleID))
        let names = Dictionary(uniqueKeysWithValues: report.apps.map { ($0.bundleID, $0.name) })
        VStack(alignment: .leading, spacing: 14) {
            kpis
            HStack(alignment: .top, spacing: 14) {
                Card(chartTitle, trailing: report.isEmpty ? nil : "其中同应用切窗 \(report.sameAppCount.formatted()) 次") {
                    if report.isEmpty {
                        EmptyStatsView(text: "这段时间还没有通过梭影的切换")
                    } else {
                        StackedBarChart(report: report, series: series, colors: colors, names: names) { bucket in
                            if report.period.kind != .day { model.drillDown(to: bucket.start) }
                        }
                        .frame(height: 210)
                    }
                }
                .frame(maxWidth: .infinity)
                Card("触发方式") {
                    DonutChart(slices: triggerSlices, centerValue: report.total.formatted(), centerLabel: "次")
                }
                .frame(width: 320)
            }
            HStack(alignment: .top, spacing: 14) {
                RankingCard(model: model, report: report, colors: colors)
                VStack(spacing: 14) {
                    PairsCard(report: report)
                    ConfirmCard(report: report)
                }
                .frame(width: 330)
            }
            Card("高峰时段", trailing: peakText) {
                HeatmapView(heat: report.heat)
            }
        }
    }

    private var chartTitle: String {
        switch report.period.kind {
        case .day: return "每小时切换次数"
        case .week: return "每日切换次数"
        case .month: return "每日切换次数（周末色浅）"
        }
    }

    private var peakText: String? {
        guard let peak = report.peak else { return nil }
        return "\(Formatters.weekdayNames[peak.weekday]) \(peak.hour):00 至 \(peak.hour + 1):00 最忙"
    }

    private var triggerSlices: [DonutChart.Slice] {
        let colors: [SwitchTrigger: Color] = [
            .commandTab: Theme.cinnabar, .commandShiftTab: Color(red: 0.24, green: 0.39, blue: 0.66),
            .commandBacktick: Color(red: 0.80, green: 0.58, blue: 0.16),
        ]
        return SwitchTrigger.allCases.map { DonutChart.Slice(label: $0.label, count: report.triggers[$0] ?? 0, color: colors[$0]!) }
    }

    private var kpis: some View {
        let calendar = report.period.calendar
        let previousName = Formatters.previousName(report.period.kind)
        let sameElapsed = report.previousIsPartial ? "同期" : ""
        return HStack(spacing: 12) {
            KPICard(symbol: "arrow.left.arrow.right", title: "总切换", value: report.total.formatted(), unit: "次",
                    change: report.change, note: "较\(previousName)\(sameElapsed) \(report.previousTotal.formatted()) 次")
            KPICard(symbol: "calendar", title: "日均", value: String(format: "%.0f", report.dailyAverage), unit: "次",
                    note: "按已过去的 \(report.elapsedDays) 天计算")
            if report.period.kind == .day {
                let peakHour = report.hours.indices.max { report.hours[$0] < report.hours[$1] }
                KPICard(symbol: "clock", title: "最忙时段",
                        value: peakHour.map { report.hours[$0] > 0 ? "\($0) 时" : "–" } ?? "–",
                        note: peakHour.map { report.hours[$0] > 0 ? "\($0):00 至 \($0 + 1):00 · \(report.hours[$0]) 次" : "暂无数据" } ?? "")
            } else {
                KPICard(symbol: "flame", title: "最忙一天",
                        value: report.busiestBucket.map { Formatters.weekday($0.start, calendar: calendar) } ?? "–",
                        note: report.busiestBucket.map { "\(Formatters.monthDay($0.start, calendar: calendar)) · \($0.total.formatted()) 次" } ?? "暂无数据")
            }
            KPICard(symbol: "star", title: "最常用", value: report.topApp?.name ?? "–",
                    note: report.topApp.map { "\($0.count.formatted()) 次 · 占 \(Formatters.percent($0.share))" } ?? "暂无数据")
        }
    }
}

/// App 排行：前 7 名 + 「其他 N 个 App」折叠项。
private struct RankingCard: View {
    @ObservedObject var model: MainModel
    let report: StatsReport
    let colors: [String: Color]
    @State private var expanded = false

    var body: some View {
        let shown = expanded ? report.apps : Array(report.apps.prefix(7))
        let rest = report.apps.dropFirst(7)
        let maxCount = report.apps.first?.count ?? 1
        Card("App 排行", trailing: "按目标 App 统计 · 点击查看详情") {
            if report.apps.isEmpty {
                EmptyStatsView(text: "暂无数据")
            } else {
                VStack(spacing: 2) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, app in
                        RankRow(rank: index + 1, app: app, color: colors[app.bundleID] ?? SeriesColors.other, maxCount: maxCount) {
                            model.openDetail(app.bundleID)
                        }
                    }
                    if !rest.isEmpty {
                        Button {
                            withAnimation { expanded.toggle() }
                        } label: {
                            HStack {
                                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                Text(expanded ? "收起" : "其他 \(rest.count) 个 App · \(rest.reduce(0) { $0 + $1.count }.formatted()) 次")
                                Spacer()
                            }
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

private struct PairsCard: View {
    let report: StatsReport

    var body: some View {
        Card("最常往返的两个 App", trailing: "来回合计") {
            if report.pairs.isEmpty {
                Text("暂无数据").font(.system(size: 12)).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(report.pairs) { pair in
                        HStack(spacing: 8) {
                            PairIcons(first: pair.first.bundleID, second: pair.second.bundleID)
                            Text(pair.first.name).font(.system(size: 12)).lineLimit(1)
                            Image(systemName: "arrow.left.arrow.right").font(.system(size: 9)).foregroundStyle(.secondary)
                            Text(pair.second.name).font(.system(size: 12)).lineLimit(1)
                            Spacer()
                            Text(pair.count.formatted()).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                            Text("次").font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

private struct ConfirmCard: View {
    let report: StatsReport

    var body: some View {
        let colors: [SwitchConfirm: Color] = [
            .releaseModifier: Theme.cinnabar, .mouseClick: Color(red: 0.24, green: 0.39, blue: 0.66),
            .enterKey: Color(red: 0.80, green: 0.58, blue: 0.16),
        ]
        Card("确认方式", trailing: "其中同应用切窗 \(report.sameAppCount.formatted()) 次") {
            VStack(spacing: 7) {
                ForEach([SwitchConfirm.releaseModifier, .mouseClick, .enterKey], id: \.self) { confirm in
                    BreakdownRow(color: colors[confirm]!, label: confirm.label, count: report.confirms[confirm] ?? 0, total: report.total)
                }
            }
        }
    }
}
