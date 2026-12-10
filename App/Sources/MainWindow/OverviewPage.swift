import AppKit
import SwiftUI
import SwitcherCore

/// 概览：今日次数、运行状态、权限健康、本周小结、更新提示。
/// 极简窄栏只有四项导航，概览不再是独立页面：这个视图暂不接入，留作以后复用（运行状态提示条已并入统计页）。
struct OverviewPage: View {
    @ObservedObject var model: MainModel
    @ObservedObject var context: MainContext
    @ObservedObject private var updates = UpdateBadge.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: "概览", subtitle: "\(Formatters.monthDay(Date(), calendar: model.calendar)) \(Formatters.weekday(Date(), calendar: model.calendar)) · 梭影 \(AppVersion.short)")
                if context.hotkeysFailed {
                    AmberBanner(symbol: "exclamationmark.triangle.fill", text: L10n.menuHotkeyFailed,
                                actionTitle: "重新启动梭影") { PermissionCenter.relaunch() }
                }
                if model.paused {
                    AmberBanner(symbol: "pause.circle.fill", text: "统计已暂停：切换照常工作，只是不再记录次数。",
                                actionTitle: "继续记录") { model.setPaused(false) }
                }
                if !PermissionCenter.allGranted {
                    AmberBanner(symbol: "lock.shield", text: "还缺少权限，⌘Tab 可能无法呼出或缩略图为空。",
                                actionTitle: "去授权") { model.page = .privacy }
                }
                todayRow
                if let week = model.weekReport {
                    weekSummary(week)
                }
                statusRow
            }
            .padding(20)
        }
        .modifier(PanelTokensModifier())
    }

    private var todayRow: some View {
        let today = model.today
        let topToday = today?.topApp
        return HStack(spacing: 12) {
            KPICard(symbol: "sun.max", title: "今日切换", value: (today?.total ?? 0).formatted(), unit: "次",
                    change: today?.change, note: "较昨天同期 \((today?.previousTotal ?? 0).formatted()) 次")
            KPICard(symbol: "star", title: "今天最常切到", value: topToday?.name ?? "–",
                    note: topToday.map { "\($0.count) 次 · 占 \(Formatters.percent($0.share))" } ?? "今天还没有切换")
            KPICard(symbol: "keyboard", title: "⌘` 同应用切窗", value: (today?.sameAppCount ?? 0).formatted(), unit: "次",
                    note: Preferences.sameAppHotkeyEnabled ? "⌘` 已启用" : "⌘` 未启用")
        }
    }

    private func weekSummary(_ week: StatsReport) -> some View {
        let colors = SeriesColors.colors(for: week.apps.prefix(8).map(\.bundleID))
        let names = Dictionary(uniqueKeysWithValues: week.apps.map { ($0.bundleID, $0.name) })
        return HStack(alignment: .top, spacing: 14) {
            Card("本周小结", trailing: Formatters.periodTitle(week.period)) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(summaryText(week)).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                    if week.isEmpty {
                        EmptyStatsView(text: "本周还没有切换记录。")
                    } else {
                        StackedBarChart(report: week, series: Array(week.apps.prefix(5).map(\.bundleID)), colors: colors, names: names) { bucket in
                            model.page = .stats
                            model.drillDown(to: bucket.start)
                        }
                        .frame(height: 170)
                    }
                    HStack {
                        Spacer()
                        Button("查看切换统计") { model.page = .stats }.controlSize(.small)
                    }
                }
            }
            Card("本周最常切到", trailing: "点击查看详情") {
                VStack(spacing: 2) {
                    ForEach(Array(week.apps.prefix(5).enumerated()), id: \.element.id) { index, app in
                        RankRow(rank: index + 1, app: app, color: colors[app.bundleID] ?? SeriesColors.other,
                                maxCount: week.apps.first?.count ?? 1, showChange: false) { model.openDetail(app.bundleID) }
                    }
                    if week.apps.isEmpty { Text("暂无数据").font(.system(size: 12)).foregroundStyle(.secondary) }
                }
            }
            .frame(width: 320)
        }
    }

    private func summaryText(_ week: StatsReport) -> String {
        guard let top = week.topApp else { return "本周还没有记录。" }
        var text = "本周已切换 \(week.total.formatted()) 次，日均 \(String(format: "%.0f", week.dailyAverage)) 次"
        if let change = week.change {
            text += "，较上周同期\(change >= 0 ? "多" : "少") \(Formatters.percent(abs(change)))"
        }
        text += "。最常切到 \(top.name)（\(top.count.formatted()) 次）"
        if let pair = week.pairs.first {
            text += pair.isSameApp
                ? "，最常在 \(pair.first.name) 内切换窗口（\(pair.count.formatted()) 次）"
                : "，最常在 \(pair.first.name) 和 \(pair.second.name) 之间来回（\(pair.count.formatted()) 次）"
        }
        return text + "。"
    }

    private var statusRow: some View {
        HStack(alignment: .top, spacing: 14) {
            Card("运行状态") {
                VStack(alignment: .leading, spacing: 8) {
                    StatusLine(ok: !context.hotkeysFailed && PermissionCenter.hasAccessibility,
                               text: context.hotkeysFailed ? "热键监听未生效" : (PermissionCenter.hasAccessibility ? "⌘Tab / ⌘⇧Tab 已接管" : "等待辅助功能权限"))
                    StatusLine(ok: Preferences.sameAppHotkeyEnabled, text: Preferences.sameAppHotkeyEnabled ? "⌘` 同应用切窗已启用" : "⌘` 同应用切窗未启用", neutral: true)
                    StatusLine(ok: !model.paused, text: model.paused ? "统计已暂停" : "正在记录切换统计（仅本机）")
                }
            }
            Card("权限") {
                VStack(alignment: .leading, spacing: 8) {
                    StatusLine(ok: PermissionCenter.hasAccessibility, text: PermissionCenter.hasAccessibility ? "辅助功能：已授权" : "辅助功能：未授权")
                    StatusLine(ok: PermissionCenter.hasScreenRecording, text: PermissionCenter.hasScreenRecording ? "屏幕录制：已授权" : "屏幕录制：未授权")
                    Button("打开权限页") { model.page = .privacy }.controlSize(.small)
                }
            }
            Card("更新") {
                VStack(alignment: .leading, spacing: 8) {
                    if updates.hasUpdate, let version = updates.latestVersion {
                        StatusLine(ok: false, text: "有新版本 \(version)")
                    } else {
                        StatusLine(ok: true, text: "当前版本 \(AppVersion.short)")
                    }
                    Text(context.lastUpdateCheck.map { "上次检查：\($0.formatted(date: .abbreviated, time: .shortened))" } ?? "还没有检查过更新")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    Button("检查更新…") { context.checkForUpdates() }.controlSize(.small)
                }
            }
        }
    }
}

struct StatusLine: View {
    let ok: Bool
    let text: String
    var neutral = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: ok ? "checkmark.circle.fill" : (neutral ? "minus.circle.fill" : "exclamationmark.circle.fill"))
                .foregroundStyle(ok ? .green : (neutral ? .secondary : .orange))
            Text(text).font(.system(size: 12))
        }
    }
}
