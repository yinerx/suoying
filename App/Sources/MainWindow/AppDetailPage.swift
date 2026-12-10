import AppKit
import SwiftUI
import SwitcherCore

/// 单个 App 详情：本期次数、占比、日均、较上期；每日趋势；24 小时分布；从哪来、去哪；触发方式。
struct AppDetailPage: View {
    @ObservedObject var model: MainModel
    let bundleID: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if let report = model.detailReport, report.appFilter == bundleID {
                    DetailBody(model: model, report: report, name: model.name(for: bundleID))
                } else {
                    EmptyStatsView(text: "正在读取…")
                }
            }
            .padding(20)
        }
        .modifier(PanelTokensModifier())
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button { model.detailApp = nil } label: {
                Image(systemName: "chevron.left").frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .keyboardShortcut("[", modifiers: .command)
            .help("返回切换统计（⌘[）")
            AppIconView(bundleID: bundleID, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.name(for: bundleID)).font(.system(size: 20, weight: .bold))
                Text("\(bundleID) · \(Formatters.periodTitle(model.period))")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            PeriodToolbar(model: model, showsPause: false, exportApp: bundleID)
            Button {
                var list = Preferences.statsExcludedBundles
                if !list.contains(bundleID) { list.append(bundleID) }
                Preferences.statsExcludedBundles = list
            } label: {
                Label(isExcluded ? "已排除" : "排除此 App", systemImage: "eye.slash")
            }
            .controlSize(.small)
            .disabled(isExcluded)
            .help("之后不再记录这个 App（既不记为目标也不记为来源），已有数据保留")
        }
    }

    private var isExcluded: Bool { Preferences.statsExcludedBundles.contains(bundleID) }
}

private struct DetailBody: View {
    @ObservedObject var model: MainModel
    let report: StatsReport
    let name: String

    var body: some View {
        let tint = AppTintCache.shared.tint(for: report.appFilter)
        let color = tint.isNeutral ? Theme.cinnabar : tint.accent.color
        let calendar = report.period.calendar
        let rank = (report.apps.firstIndex { $0.bundleID == report.appFilter } ?? -1) + 1
        let share = report.grandTotal > 0 ? Double(report.total) / Double(report.grandTotal) : 0
        let peakHour = report.hours.indices.max { report.hours[$0] < report.hours[$1] }
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                KPICard(symbol: "arrow.down.right", title: "\(Formatters.relativePeriodName(report.period))切换到",
                        value: report.total.formatted(), unit: "次", change: report.change,
                        note: "较\(Formatters.previousName(report.period.kind))\(report.previousIsPartial ? "同期" : "") \(report.previousTotal.formatted()) 次")
                KPICard(symbol: "chart.pie", title: "占全部切换", value: String(format: "%.1f", share * 100), unit: "%",
                        note: rank > 0 ? "排名第 \(rank) / 共 \(report.apps.count) 个 App" : "本期没有记录")
                KPICard(symbol: "calendar", title: "日均", value: String(format: "%.0f", report.dailyAverage), unit: "次",
                        note: report.busiestBucket.map { report.period.kind == .day ? "按 1 天计算" : "\(Formatters.weekday($0.start, calendar: calendar))最多 · \($0.total) 次" } ?? "暂无数据")
                KPICard(symbol: "clock", title: "最活跃时段",
                        value: peakHour.map { report.hours[$0] > 0 ? "\($0) 时" : "–" } ?? "–",
                        note: peakHour.map { report.hours[$0] > 0 ? "\($0):00 至 \($0 + 1):00 · \(report.hours[$0]) 次" : "暂无数据" } ?? "")
            }
            HStack(alignment: .top, spacing: 14) {
                Card(trendTitle) {
                    SimpleBarChart(
                        values: report.buckets.map(\.total),
                        labels: report.buckets.map { bucketLabel($0) },
                        color: color,
                        tickEvery: report.period.kind == .month ? 5 : (report.period.kind == .day ? 3 : 1)
                    )
                    .frame(height: 170)
                }
                Card("一天中的时段分布", trailing: "\(Formatters.relativePeriodName(report.period))合计") {
                    SimpleBarChart(values: report.hours, labels: (0..<24).map { "\($0)" }, color: color, tickEvery: 3)
                        .frame(height: 170)
                }
            }
            HStack(alignment: .top, spacing: 14) {
                FlowCard(title: "最常从哪里切来", trailing: "来源 App", apps: report.sources, selfBundleID: report.appFilter)
                FlowCard(title: "切走之后去哪", trailing: "去向 App", apps: report.destinations, selfBundleID: report.appFilter)
                Card("触发方式") {
                    VStack(spacing: 7) {
                        BreakdownRow(color: Theme.cinnabar, label: "⌘Tab", count: report.triggers[.commandTab] ?? 0, total: report.total)
                        BreakdownRow(color: Color(red: 0.24, green: 0.39, blue: 0.66), label: "⌘⇧Tab", count: report.triggers[.commandShiftTab] ?? 0, total: report.total)
                        BreakdownRow(color: Color(red: 0.80, green: 0.58, blue: 0.16), label: "⌘`", count: report.triggers[.commandBacktick] ?? 0, total: report.total)
                        BreakdownRow(color: SeriesColors.other, label: SwitchTrigger.other.label, count: report.triggers[.other] ?? 0, total: report.total)
                        Divider()
                        HStack {
                            Text("同应用切窗").font(.system(size: 12))
                            Spacer()
                            Text(report.sameAppCount.formatted()).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        }
                    }
                }
                .frame(width: 260)
            }
        }
    }

    private var trendTitle: String {
        switch report.period.kind {
        case .day: return "每小时切换到 \(name) 的次数"
        default: return "每天切换到 \(name) 的次数"
        }
    }

    private func bucketLabel(_ bucket: StatsBucket) -> String {
        let calendar = report.period.calendar
        switch report.period.kind {
        case .day: return "\(bucket.index)"
        case .week: return Formatters.weekday(bucket.start, calendar: calendar)
        case .month: return "\(calendar.component(.day, from: bucket.start))"
        }
    }
}

/// 来源 / 去向。这个 App 自己（a → a，同一个 App 内的窗口切换）写成「↻ App 内切换窗口」，与统计页 ① 一致。
/// 每次在 App 内换窗口既是「从它切来」也是「切到它」，所以两张卡各列一行、次数相同；卡片底部注明是同一批次数，
/// 免得被看成两种不同的来回。
private struct FlowCard: View {
    let title: String
    let trailing: String
    let apps: [AppCount]
    let selfBundleID: String?

    static let sameAppNote = "「App 内切换窗口」是同一批次数：每次在这个 App 内换窗口，既是从它切来，也是切到它，两边各列一次。"

    var body: some View {
        let maxCount = apps.first?.count ?? 1
        let colors = SeriesColors.colors(for: apps.map(\.bundleID))
        Card(title, trailing: trailing) {
            if apps.isEmpty {
                Text("暂无数据").font(.system(size: 12)).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 2) {
                    ForEach(apps) { app in
                        row(app, color: colors[app.bundleID] ?? SeriesColors.other, maxCount: maxCount)
                    }
                }
                if apps.contains(where: { $0.bundleID == selfBundleID }) {
                    Text(Self.sameAppNote)
                        .font(.system(size: 10.5)).foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder private func row(_ app: AppCount, color: Color, maxCount: Int) -> some View {
        if app.bundleID == selfBundleID {
            SameAppFlowRow(app: app, color: color, maxCount: maxCount)
        } else {
            RankRow(rank: nil, app: app, color: color, maxCount: maxCount, showChange: false)
        }
    }
}

/// 来源 / 去向里的 a → a 一行：图标、「↻ App 内切换窗口」、细条、次数、占比。
private struct SameAppFlowRow: View {
    let app: AppCount
    let color: Color
    let maxCount: Int

    var body: some View {
        HStack(spacing: 10) {
            AppIconView(bundleID: app.bundleID, size: 22)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary)
                    Text("App 内切换窗口").font(.system(size: 12, weight: .medium)).lineLimit(1)
                    Spacer()
                    Text(app.count.formatted()).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    Text("次").font(.system(size: 10)).foregroundStyle(.secondary)
                }
                ProportionBar(fraction: Double(app.count) / Double(max(maxCount, 1)), color: color, height: 4)
            }
            Text(Formatters.percent(app.share))
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 46, alignment: .trailing)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("在 \(app.name) 内切换窗口，\(app.count) 次，占 \(Formatters.percent(app.share))")
    }
}
