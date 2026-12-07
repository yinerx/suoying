import AppKit
import Combine
import SwiftUI
import SwitcherCore

/// 主窗口侧栏的页面。
enum MainPage: String, CaseIterable, Identifiable {
    case overview, stats, appearance, behavior, privacy, permissions, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "概览"
        case .stats: return "切换统计"
        case .appearance: return "外观"
        case .behavior: return "切换行为"
        case .privacy: return "数据与隐私"
        case .permissions: return "权限"
        case .about: return "更新与关于"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .stats: return "chart.bar.xaxis"
        case .appearance: return "circle.lefthalf.filled"
        case .behavior: return "arrow.left.arrow.right"
        case .privacy: return "lock"
        case .permissions: return "checkmark.shield"
        case .about: return "arrow.triangle.2.circlepath"
        }
    }

    var isSetting: Bool {
        switch self {
        case .overview, .stats: return false
        default: return true
        }
    }
}

/// 主窗口的状态：当前页、统计周期、正在看的 App 详情、报告数据。
@MainActor
final class MainModel: ObservableObject {
    @Published var page: MainPage = .overview {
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

    @Published private(set) var report: StatsReport?
    @Published private(set) var detailReport: StatsReport?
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
        let now = Date()
        Task {
            async let main = recorder.report(period: period)
            async let week = recorder.report(period: StatsPeriod(kind: .week, containing: now, calendar: calendar))
            async let day = recorder.report(period: StatsPeriod(kind: .day, containing: now, calendar: calendar))
            async let pauses = recorder.pauseRanges()
            async let range = recorder.recordedRange()
            var detailResult: StatsReport?
            if let detail { detailResult = await recorder.report(period: period, appFilter: detail) }
            let (mainResult, weekResult, dayResult, pauseResult, rangeResult) = await (main, week, day, pauses, range)
            guard generation == loadGeneration else { return }
            report = mainResult
            weekReport = weekResult
            today = dayResult
            detailReport = detailResult
            pausedRanges = pauseResult
            recordedRange = rangeResult
            updateTint()
        }
    }

    /// 概览与统计页用本周排名第一的 App 主色；App 详情用该 App 的主色；没有数据用中性色。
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
