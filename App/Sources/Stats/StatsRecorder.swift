import AppKit
import SwitcherCore

/// 切换统计的记录与查询入口（App 侧唯一持有可写数据库的地方）。
///
/// - 切换次数：前台 App 变化（任何方式）由 `SwitchDetector` 判定 A → B；梭影的跨 App 提交只给这次变化补上触发与确认方式，
///   不单独计数；梭影在同一个 App 的窗口之间切换前台不变，按提交记一次。先进内存，每 30 秒、系统休眠前、退出前批量落盘。
/// - 停留时长：`ForegroundObserver` 把所有途径的前台变化、系统睡眠 / 显示器休眠 / 锁屏 / 切换用户喂给 `DwellTracker`，
///   每次落盘前先结算正在进行的一段（只结算到最后一次操作，无操作满 5 分钟回溯截断；前台 App 阻止显示器休眠时照常计时）。
/// - 查询：先把内存里的增量落盘，再在同一个串行队列上读，界面与命令行看到的数字一致。
/// - 暂停、排除名单、保留时长都读 `Preferences`。
@MainActor
final class StatsRecorder: ObservableObject {
    static let didFlush = Notification.Name("SuoyingStatsDidFlush")
    static let flushInterval: TimeInterval = 30

    /// 今天已切换的次数（含未落盘的部分），菜单栏与概览页用。
    @Published private(set) var todayCount = 0
    /// 数据库打不开时的错误说明（主窗口「数据与隐私」页显示）。
    @Published private(set) var storeError: String?

    let calendar = StatsPeriod.standardCalendar()
    private let queue = DispatchQueue(label: "io.github.yinerx.suoying.stats", qos: .utility)
    private let store: StatsStore?
    private var batch = StatsBatch()
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var todayKey = 0
    private var lastPaused: Bool
    private var tracker: DwellTracker
    private var detector: SwitchDetector
    private var windowDetector = WindowSwitchDetector()
    private var foreground: ForegroundObserver?

    init(url: URL = StatsStore.defaultURL) {
        do {
            store = try StatsStore(url: url, mode: .readWrite)
        } catch {
            store = nil
            storeError = String(describing: error)
            NSLog("Suoying stats: \(error)")
        }
        lastPaused = Preferences.statsPaused
        tracker = DwellTracker(
            frontmost: ForegroundObserver.frontmostApp, at: Date(),
            excluded: Set(Preferences.statsExcludedBundles), holds: lastPaused ? [.paused] : []
        )
        detector = SwitchDetector(
            frontmost: ForegroundObserver.frontmostApp, ownBundleID: Bundle.main.bundleIdentifier ?? "io.github.yinerx.suoying"
        )
        syncPauseState()
        noteAllSwitchesSince()
        applyRetention()
        refreshTodayCount()
        startTimers()
    }

    var databaseURL: URL { store?.url ?? StatsStore.defaultURL }
    var isAvailable: Bool { store != nil }

    // MARK: 记录

    /// 梭影提交了一次切换。跨 App 的不在这里计数：等前台真的变过去，由 `handle(.activated)` 计一次（带上这次的触发与确认方式）。
    /// 同一个 App 内的窗口切换（a → a）在这里按梭影的提交计数，并告诉 `WindowSwitchDetector`，随后的焦点窗口变化不再重复计。
    func record(_ record: SwitchRecord, chosenIsFrontWindow: Bool, window: WindowIdentity?) {
        guard !chosenIsFrontWindow else { return }
        guard record.isSameApp else {
            detector.noteCommit(SwitcherCommit(
                targetBundleID: record.target.bundleID, trigger: record.trigger, confirm: record.confirm, date: record.date
            ))
            return
        }
        if let window { windowDetector.noteSwitcherWindow(window, at: record.date) }
        count(record)
    }

    /// 焦点窗口变了（AX 线程采样后回到主线程）。等 `activationSettle` 秒再判断，
    /// 这样不论 AX 通知与前台 App 变化的通知谁先到，App 切换带来的重新聚焦都能认出来。
    func windowFocused(_ sample: WindowFocusSample) {
        DispatchQueue.main.asyncAfter(deadline: .now() + WindowSwitchDetector.activationSettle) { [weak self] in
            MainActor.assumeIsolated { self?.evaluateWindowFocus(sample) }
        }
    }

    /// 不经梭影的同一个 App 内的窗口切换：记一次 a → a（其他方式）。
    private func evaluateWindowFocus(_ sample: WindowFocusSample) {
        let front = NSWorkspace.shared.frontmostApplication
        let isFrontmost = front?.processIdentifier == sample.pid
        guard windowDetector.focusChanged(sample, isFrontmost: isFrontmost), let front else { return }
        let app = ForegroundObserver.ref(front)
        count(SwitchRecord(date: sample.date, target: app, source: app, trigger: .other, confirm: .other))
    }

    /// 切换面板的会话开始 / 结束（面板不激活梭影，这只是兜底，见 `SwitchDetector`）。
    func switcherSession(active: Bool) {
        if active { detector.beginSession() } else { detector.endSession() }
    }

    private func count(_ record: SwitchRecord) {
        let counts = SwitchCountingPolicy.shouldCount(
            record, chosenIsFrontWindow: false,
            paused: Preferences.statsPaused, excluded: Set(Preferences.statsExcludedBundles)
        )
        guard counts, store != nil else { return }
        batch.add(record, calendar: calendar)
        let key = DayKey.make(record.date, calendar: calendar)
        if key != todayKey {
            todayKey = key
            todayCount = 0
        }
        todayCount += 1
    }

    /// 前台变化与系统状态：判定切换、结算停留时长。系统睡眠前先截断再同步落盘，锁屏、显示器休眠时立即截断并落盘。
    private func handle(_ event: ForegroundEvent) {
        let now = Date()
        switch event {
        case let .activated(app, pid):
            if let pid { windowDetector.appActivated(pid: pid, at: now) }
            activated(app, at: now)
        case .hold(let reason):
            addDwell(tracker.hold(reason, at: now))
            if reason == .systemSleep { flushSynchronously() } else { flush() }
        case .release(let reason):
            // 唤醒、解锁期间前台 App 可能变了，先对齐（不算切换；暂停中不会开始计时，也不算切入）。
            let front = ForegroundObserver.frontmostApp
            detector.resync(front)
            addDwell(tracker.activate(front, at: now))
            tracker.release(reason, at: now)
        }
    }

    private func activated(_ app: AppRef?, at date: Date) {
        let outcome = detector.activate(app, at: date)
        if outcome == .ignored { return }
        if case .switched(let record) = outcome { count(record) }
        addDwell(tracker.activate(app, at: date))
    }

    /// 新口径从哪一天开始：第一次运行新版本时写进 settings（已有的不覆盖）。
    /// - `all_switches_since`：起记录所有方式的跨 App 切换，之前只有经梭影的；
    /// - `window_switches_since`：起同一个 App 内的窗口切换也算所有方式并进 ①③，之前只有经梭影的（只在 hourly 的 same_app 行与 pair_daily 里）。
    private func noteAllSwitchesSince() {
        guard let store else { return }
        let day = String(DayKey.make(Date(), calendar: calendar))
        queue.async {
            for key in [StatsStore.allSwitchesSinceKey, StatsStore.windowSwitchesSinceKey] {
                let existing = (try? store.setting(key)) ?? nil
                if existing == nil { try? store.setSetting(key, day) }
            }
        }
    }

    /// 结算正在进行的一段（处理空闲）。落盘前调用。
    private func settleDwell() {
        let now = Date()
        addDwell(tracker.tick(
            now: now, lastInput: ForegroundObserver.lastInput(now: now),
            displaySleepPrevented: ForegroundObserver.frontmostPreventsDisplaySleep()
        ))
    }

    private func addDwell(_ segment: DwellSegment?) {
        guard let segment, store != nil, !Preferences.statsPaused else { return }
        batch.add(segment, calendar: calendar)
    }

    /// 把内存里的增量落盘。`completion` 在主线程回调。
    func flush(completion: (() -> Void)? = nil) {
        settleDwell()
        guard let store, !batch.isEmpty else {
            completion?()
            return
        }
        let pending = batch
        batch = StatsBatch()
        queue.async {
            do {
                try store.apply(pending)
            } catch {
                NSLog("Suoying stats flush failed: \(error)")
            }
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: Self.didFlush, object: nil)
                completion?()
            }
        }
    }

    /// 退出前同步落盘。
    func flushSynchronously() {
        settleDwell()
        guard let store, !batch.isEmpty else { return }
        let pending = batch
        batch = StatsBatch()
        queue.sync {
            try? store.apply(pending)
        }
    }

    // MARK: 查询

    /// 在串行队列上执行只读工作（先落盘）。数据库不可用时返回 nil。
    func read<T>(_ work: @escaping (StatsStore) throws -> T) async -> T? {
        await withCheckedContinuation { continuation in
            flush { [queue, store] in
                guard let store else {
                    continuation.resume(returning: nil)
                    return
                }
                queue.async {
                    let value = try? work(store)
                    continuation.resume(returning: value)
                }
            }
        }
    }

    func report(period: StatsPeriod, appFilter: String? = nil) async -> StatsReport? {
        let now = Date()
        return await read { try StatsQuery.report(store: $0, period: period, now: now, appFilter: appFilter) }
    }

    func detailCSV(period: StatsPeriod, appFilter: String? = nil) async -> String? {
        let calendar = calendar
        return await read { store in
            var rows = try store.hourlyRows(fromDay: period.firstDayKey, toDay: period.lastDayKey)
            if let appFilter { rows = rows.filter { $0.bundleID == appFilter } }
            let names = try store.appMeta().mapValues(\.name)
            return StatsExport.detailCSV(rows: rows, names: names, calendar: calendar)
        }
    }

    func breakdowns(period: StatsPeriod, day: Date, app: String?) async -> StatsBreakdowns? {
        await read { try StatsQuery.breakdowns(store: $0, period: period, day: day, preferredApp: app, pairLimit: 4) }
    }

    func dwellCSV(period: StatsPeriod?) async -> String? {
        let calendar = calendar
        return await read { store in
            let rows = try store.dwellRows(fromDay: period?.firstDayKey ?? 0, toDay: period?.lastDayKey ?? 99_999_999)
            let names = try store.appMeta().mapValues(\.name)
            return StatsExport.dwellCSV(rows: rows, names: names, calendar: calendar)
        }
    }

    /// 全部记录的切换明细（「先导出明细」用）。
    func allDetailCSV() async -> String? {
        let calendar = calendar
        return await read { store in
            let rows = try store.hourlyRows(fromDay: 0, toDay: 99_999_999)
            let names = try store.appMeta().mapValues(\.name)
            return StatsExport.detailCSV(rows: rows, names: names, calendar: calendar)
        }
    }

    func pauseRanges() async -> [StatsStore.PauseRange] {
        await read { try $0.pauseRanges() } ?? []
    }

    func recordedRange() async -> (first: Int, last: Int)? {
        await read { try $0.dayRange() } ?? nil
    }

    // MARK: 清除

    func clearAll() async {
        batch = StatsBatch()
        // 正在进行的一段从清除这一刻重新算，清除前的部分不再写回。
        _ = tracker.settle(at: Date())
        _ = await read { try $0.deleteAll() }
        refreshTodayCount()
        NotificationCenter.default.post(name: Self.didFlush, object: nil)
    }

    func clear(before date: Date) async {
        let key = DayKey.make(date, calendar: calendar)
        _ = await read { try $0.deleteBefore(day: key) }
        refreshTodayCount()
        NotificationCenter.default.post(name: Self.didFlush, object: nil)
    }

    // MARK: 内部

    private func refreshTodayCount() {
        let now = Date()
        todayKey = DayKey.make(now, calendar: calendar)
        let period = StatsPeriod(kind: .day, containing: now, calendar: calendar)
        Task {
            if let report = await report(period: period) {
                todayCount = report.total
            }
        }
    }

    private func syncPauseState() {
        guard let store else { return }
        let paused = Preferences.statsPaused
        let now = Date()
        queue.async { try? store.notePause(paused, at: now) }
    }

    /// 保留时长：启动时、改设置时、每天第一次落盘时清掉超期的行。
    private func applyRetention() {
        let months = Preferences.statsRetentionMonths
        guard let store, months > 0,
              let cutoff = calendar.date(byAdding: .month, value: -months, to: calendar.startOfDay(for: Date()))
        else { return }
        let key = DayKey.make(cutoff, calendar: calendar)
        queue.async { _ = try? store.deleteBefore(day: key) }
    }

    private func startTimers() {
        let timer = Timer(timeInterval: Self.flushInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.flush()
                let key = DayKey.make(Date(), calendar: self.calendar)
                if key != self.todayKey {
                    self.applyRetention()
                    self.refreshTodayCount()
                }
            }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // 系统休眠前的同步落盘也在这里（`handle(.hold(.systemSleep))`）。
        foreground = ForegroundObserver { [weak self] event in self?.handle(event) }
        observers.append(NotificationCenter.default.addObserver(
            forName: Preferences.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.preferencesChanged() }
        })
    }

    private func preferencesChanged() {
        let paused = Preferences.statsPaused
        let now = Date()
        if paused != lastPaused {
            lastPaused = paused
            pauseDwell(paused, at: now)
            flush()
            syncPauseState()
        }
        addDwell(tracker.setExcluded(Set(Preferences.statsExcludedBundles), at: now))
        applyRetention()
    }

    /// 暂停记录：截到暂停这一刻（这段照常记下）；继续记录：从这一刻重新计时。
    private func pauseDwell(_ paused: Bool, at date: Date) {
        if paused {
            let segment = tracker.hold(.paused, at: date)
            if let segment, store != nil { batch.add(segment, calendar: calendar) }
        } else {
            tracker.release(.paused, at: date)
        }
    }
}
