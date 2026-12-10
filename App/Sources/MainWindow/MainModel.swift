import AppKit
import Combine
import SwiftUI
import SwitcherCore

/// 主窗口侧栏的四个页面（极简窄栏）。原来的七个页面并入这四项：
/// - 统计：切换统计、App 详情（原「概览」的运行状态提示条也在这一页顶部）
/// - 行为：切换行为、外观
/// - 隐私：权限、数据与隐私
/// - 关于：更新与关于、命令行工具
enum MainPage: String, CaseIterable, Identifiable {
    case stats, behavior, privacy, about

    var id: String { rawValue }

    /// 侧栏里的短文字。
    var title: String {
        switch self {
        case .stats: return "统计"
        case .behavior: return "行为"
        case .privacy: return "隐私"
        case .about: return "关于"
        }
    }

    var symbol: String {
        switch self {
        case .stats: return "chart.bar.xaxis"
        case .behavior: return "arrow.left.arrow.right"
        case .privacy: return "lock"
        case .about: return "info.circle"
        }
    }
}

/// 主窗口的状态：当前页、统计周期、正在看的 App 详情、报告数据。
@MainActor
final class MainModel: ObservableObject {
    @Published var page: MainPage = .stats {
        didSet {
            if page != .stats, detailApp != nil { detailApp = nil }
            updateTint()
        }
    }
    @Published var periodKind: StatsPeriod.Kind = Preferences.statsPeriod {
        didSet {
            Preferences.statsPeriod = periodKind
            reload()
        }
    }
    /// 周期里的任意一天。
    @Published var anchor = Date() { didSet { reload() } }
    /// 非空时右侧显示单个 App 详情。
    @Published var detailApp: String? { didSet { reload() } }
    /// 统计页 ③ 看的那一天：默认今天，不跟随上方的周期。
    @Published var switchDay = Date() { didSet { reload() } }
    /// 统计页 ③ 选中的 App；nil 或当天没有它的记录时，显示当天切到次数最多的 App。
    @Published var switchApp: String? { didSet { reload() } }

    @Published private(set) var report: StatsReport?
    @Published private(set) var detailReport: StatsReport?
    /// 统计页 ①（分方向的 App 对）、②（停留时长）、③（单个 App 的一天）。
    @Published private(set) var breakdowns: StatsBreakdowns?
    /// 本周（含今天）的报告：侧栏「本周最常切到」与概览页、底色都用它。
    @Published private(set) var weekReport: StatsReport?
    @Published private(set) var today: StatsReport?
    @Published private(set) var pausedRanges: [StatsStore.PauseRange] = []
    @Published private(set) var recordedRange: (first: Int, last: Int)?
    @Published var paused = Preferences.statsPaused
    /// 右侧面板底色用的 App 主色（变化时动画过渡）。
    @Published private(set) var panelTint: AppTint = .neutral

    let recorder: StatsRecorder
    let calendar: Calendar
    private var observers: [NSObjectProtocol] = []
    private var loadGeneration = 0

    init(recorder: StatsRecorder) {
        self.recorder = recorder
        self.calendar = recorder.calendar
        observers.append(NotificationCenter.default.addObserver(
            forName: StatsRecorder.didFlush, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.reload() }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: Preferences.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.paused != Preferences.statsPaused { self.paused = Preferences.statsPaused }
            }
        })
    }

    var period: StatsPeriod { StatsPeriod(kind: periodKind, containing: anchor, calendar: calendar) }

    var canGoForward: Bool { period.end <= Date() }

    var isCurrentPeriod: Bool { period.contains(Date()) }

    func step(_ delta: Int) {
        let target = delta < 0 ? period.previous : period.next
        if delta > 0, target.start > Date() { return }
        anchor = target.start.addingTimeInterval(3600)
    }

    func goToToday() { anchor = Date() }

    /// 图表里点某一天：下钻到「天」。
    func drillDown(to date: Date) {
        anchor = date.addingTimeInterval(3600)
        periodKind = .day
    }

    func openDetail(_ bundleID: String) {
        if page != .stats { page = .stats }
        detailApp = bundleID
    }

    func setPaused(_ value: Bool) {
        Preferences.statsPaused = value
        paused = value
    }

    func reload() {
        loadGeneration += 1
        let generation = loadGeneration
        let period = period
        let detail = detailApp
        let switchDay = switchDay
        let switchApp = switchApp
        let now = Date()
        Task {
            async let main = recorder.report(period: period)
            async let week = recorder.report(period: StatsPeriod(kind: .week, containing: now, calendar: calendar))
            async let day = recorder.report(period: StatsPeriod(kind: .day, containing: now, calendar: calendar))
            async let pauses = recorder.pauseRanges()
            async let range = recorder.recordedRange()
            async let extras = recorder.breakdowns(period: period, day: switchDay, app: switchApp)
            var detailResult: StatsReport?
            if let detail { detailResult = await recorder.report(period: period, appFilter: detail) }
            let (mainResult, weekResult, dayResult, pauseResult, rangeResult) = await (main, week, day, pauses, range)
            let extrasResult = await extras
            guard generation == loadGeneration else { return }
            breakdowns = extrasResult
            report = mainResult
            weekReport = weekResult
            today = dayResult
            detailReport = detailResult
            pausedRanges = pauseResult
            recordedRange = rangeResult
            updateTint()
        }
    }

    /// 统计页与其他页用本周排名第一的 App 主色；App 详情用该 App 的主色；没有数据用中性色。
    func updateTint() {
        let bundle: String?
        if page == .stats, let detailApp {
            bundle = detailApp
        } else {
            bundle = weekReport?.topApp?.bundleID
        }
        let tint = AppTintCache.shared.tint(for: bundle)
        if tint != panelTint { panelTint = tint }
    }

    func name(for bundleID: String) -> String {
        report?.apps.first { $0.bundleID == bundleID }?.name
            ?? weekReport?.apps.first { $0.bundleID == bundleID }?.name
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
                .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
            ?? bundleID
    }
}
