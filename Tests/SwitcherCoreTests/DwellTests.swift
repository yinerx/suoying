import SQLite3
import XCTest
@testable import SwitcherCore

/// 停留时长：计时（DwellTracker）、按小时切段（DwellSlicer）、聚合与存储，以及统计页 ①、③ 的聚合。
final class DwellTests: XCTestCase {
    private let calendar = StatsPeriod.standardCalendar(timeZone: TimeZone(identifier: "Asia/Shanghai")!)

    private func date(_ text: String, hour: Int = 12, minute: Int = 0, second: Int = 0) -> Date {
        let parts = text.split(separator: "-").map { Int($0)! }
        return calendar.date(from: DateComponents(
            year: parts[0], month: parts[1], day: parts[2], hour: hour, minute: minute, second: second
        ))!
    }

    private let xcode = AppRef(bundleID: "com.apple.dt.Xcode", name: "Xcode")
    private let safari = AppRef(bundleID: "com.apple.Safari", name: "Safari")
    private let terminal = AppRef(bundleID: "com.apple.Terminal", name: "终端")
    private let vault = AppRef(bundleID: "com.1password.1password", name: "1Password")

    // MARK: 计时

    func testActivationClosesPreviousSegment() {
        let start = date("2026-12-09", hour: 9)
        var tracker = DwellTracker(frontmost: xcode, at: start)
        let first = tracker.activate(safari, at: start.addingTimeInterval(90))
        XCTAssertEqual(first?.app, xcode)
        XCTAssertEqual(first?.duration, 90)
        XCTAssertEqual(first?.isVisit, false, "启动时已在前台的 App 不算一次切入")
        let second = tracker.activate(xcode, at: start.addingTimeInterval(150))
        XCTAssertEqual(second?.app, safari)
        XCTAssertEqual(second?.duration, 60)
        XCTAssertEqual(second?.isVisit, true)
    }

    func testSameAppActivationIsIgnored() {
        let start = date("2026-12-09", hour: 9)
        var tracker = DwellTracker(frontmost: xcode, at: start)
        XCTAssertNil(tracker.activate(xcode, at: start.addingTimeInterval(30)))
        XCTAssertEqual(tracker.settle(at: start.addingTimeInterval(60))?.duration, 60, "同一个 App 再次激活不打断计时")
    }

    func testSleepHoldsAndWakeResumesWithoutVisit() {
        let start = date("2026-12-09", hour: 9)
        var tracker = DwellTracker(frontmost: xcode, at: start)
        let beforeSleep = tracker.hold(.systemSleep, at: start.addingTimeInterval(600))
        XCTAssertEqual(beforeSleep?.duration, 600)
        // 休眠期间不计时，也不会产生停留。
        XCTAssertNil(tracker.timingApp)
        XCTAssertNil(tracker.settle(at: start.addingTimeInterval(3600)))
        tracker.release(.systemSleep, at: start.addingTimeInterval(4000))
        let afterWake = tracker.settle(at: start.addingTimeInterval(4060))
        XCTAssertEqual(afterWake?.start, start.addingTimeInterval(4000))
        XCTAssertEqual(afterWake?.duration, 60)
        XCTAssertEqual(afterWake?.isVisit, false, "唤醒后恢复计时不算切入")
    }

    func testMultipleHoldsNeedAllReleased() {
        let start = date("2026-12-09", hour: 9)
        var tracker = DwellTracker(frontmost: xcode, at: start)
        _ = tracker.hold(.screensSleep, at: start.addingTimeInterval(10))
        _ = tracker.hold(.sessionInactive, at: start.addingTimeInterval(20))
        tracker.release(.screensSleep, at: start.addingTimeInterval(30))
        XCTAssertNil(tracker.timingApp, "还在别的用户会话里，不恢复")
        tracker.release(.sessionInactive, at: start.addingTimeInterval(40))
        XCTAssertEqual(tracker.timingApp, xcode)
    }

    func testPausedTrackerRecordsNothingUntilResumed() {
        let start = date("2026-12-09", hour: 9)
        var tracker = DwellTracker(frontmost: xcode, at: start, holds: [.paused])
        XCTAssertNil(tracker.activate(safari, at: start.addingTimeInterval(60)))
        XCTAssertNil(tracker.settle(at: start.addingTimeInterval(120)))
        tracker.release(.paused, at: start.addingTimeInterval(180))
        let segment = tracker.activate(terminal, at: start.addingTimeInterval(240))
        XCTAssertEqual(segment?.app, safari, "继续记录后，当前前台 App 从那一刻起计时")
        XCTAssertEqual(segment?.duration, 60)
    }

    func testExcludedAppIsNotTimed() {
        let start = date("2026-12-09", hour: 9)
        var tracker = DwellTracker(frontmost: xcode, at: start, excluded: [vault.bundleID])
        _ = tracker.activate(vault, at: start.addingTimeInterval(10))
        XCTAssertNil(tracker.timingApp)
        XCTAssertNil(tracker.activate(xcode, at: start.addingTimeInterval(70)), "排除的 App 不产生停留")
        // 排除名单变化：正在计时的 App 被排除就截断。
        let cut = tracker.setExcluded([vault.bundleID, xcode.bundleID], at: start.addingTimeInterval(100))
        XCTAssertEqual(cut?.app, xcode)
        XCTAssertEqual(cut?.duration, 30)
        XCTAssertNil(tracker.timingApp)
        _ = tracker.setExcluded([], at: start.addingTimeInterval(130))
        XCTAssertEqual(tracker.timingApp, xcode)
    }

    func testTickSettlesOnlyUpToLastInput() {
        let start = date("2026-12-09", hour: 9)
        var tracker = DwellTracker(frontmost: xcode, at: start)
        let segment = tracker.tick(now: start.addingTimeInterval(30), lastInput: start.addingTimeInterval(20))
        XCTAssertEqual(segment?.duration, 20, "最后一次操作之后的部分先不结算")
        let next = tracker.tick(now: start.addingTimeInterval(60), lastInput: start.addingTimeInterval(55))
        XCTAssertEqual(next?.start, start.addingTimeInterval(20))
        XCTAssertEqual(next?.duration, 35)
    }

    func testIdleTruncatesBackToLastInputAndResumes() {
        let start = date("2026-12-09", hour: 9)
        var tracker = DwellTracker(frontmost: xcode, at: start)
        let lastInput = start.addingTimeInterval(100)
        // 无操作还不到阈值：只结算到最后一次操作。
        XCTAssertEqual(tracker.tick(now: start.addingTimeInterval(200), lastInput: lastInput)?.duration, 100)
        // 无操作满 5 分钟：回溯截断到最后一次操作，不再计时。
        let idleNow = lastInput.addingTimeInterval(DwellTracker.idleThreshold + 10)
        XCTAssertNil(tracker.tick(now: idleNow, lastInput: lastInput))
        XCTAssertTrue(tracker.holds.contains(.idle))
        XCTAssertNil(tracker.timingApp)
        // 回来了：从那次操作起恢复。
        let back = idleNow.addingTimeInterval(600)
        XCTAssertNil(tracker.tick(now: back.addingTimeInterval(5), lastInput: back))
        XCTAssertFalse(tracker.holds.contains(.idle))
        let resumed = tracker.tick(now: back.addingTimeInterval(40), lastInput: back.addingTimeInterval(30))
        XCTAssertEqual(resumed?.start, back)
        XCTAssertEqual(resumed?.duration, 30)
        XCTAssertEqual(resumed?.isVisit, false)
    }

    func testDisplaySleepAssertionKeepsTimingWhileIdle() {
        let start = date("2026-12-09", hour: 20)
        var tracker = DwellTracker(frontmost: safari, at: start)
        let lastInput = start.addingTimeInterval(10)
        // 键鼠早已空闲，但前台 App 在放视频（阻止显示器休眠）：照常结算到现在。
        let watching = tracker.tick(now: start.addingTimeInterval(1800), lastInput: lastInput, displaySleepPrevented: true)
        XCTAssertEqual(watching?.duration, 1800)
        XCTAssertFalse(tracker.holds.contains(.idle))
        // 视频停了：从这里起按空闲处理，已经结算的时间不回退。
        XCTAssertNil(tracker.tick(now: start.addingTimeInterval(1830), lastInput: lastInput, displaySleepPrevented: false))
        XCTAssertTrue(tracker.holds.contains(.idle))
        // 又开始放：从这一刻恢复计时。
        XCTAssertNil(tracker.tick(now: start.addingTimeInterval(2000), lastInput: lastInput, displaySleepPrevented: true))
        XCTAssertEqual(tracker.settle(at: start.addingTimeInterval(2060))?.start, start.addingTimeInterval(2000))
    }

    func testScreenLockStopsAndUnlockResumes() {
        let start = date("2026-12-09", hour: 9)
        var tracker = DwellTracker(frontmost: xcode, at: start)
        let locked = tracker.hold(.screenLocked, at: start.addingTimeInterval(120))
        XCTAssertEqual(locked?.duration, 120, "锁屏立即截断")
        XCTAssertNil(tracker.tick(now: start.addingTimeInterval(600), lastInput: start.addingTimeInterval(590)))
        tracker.release(.screenLocked, at: start.addingTimeInterval(900))
        XCTAssertEqual(tracker.settle(at: start.addingTimeInterval(960))?.start, start.addingTimeInterval(900))
    }

    func testActivationDuringIdleStartsNewSegment() {
        let start = date("2026-12-09", hour: 9)
        var tracker = DwellTracker(frontmost: xcode, at: start)
        _ = tracker.tick(now: start.addingTimeInterval(DwellTracker.idleThreshold + 1), lastInput: start)
        XCTAssertNil(tracker.timingApp)
        let switchTime = start.addingTimeInterval(1000)
        XCTAssertNil(tracker.activate(safari, at: switchTime))
        XCTAssertEqual(tracker.timingApp, safari, "切到前台说明有人在操作，解除空闲")
        let segment = tracker.activate(xcode, at: switchTime.addingTimeInterval(45))
        XCTAssertEqual(segment?.duration, 45)
        XCTAssertEqual(segment?.isVisit, true)
    }

    // MARK: 切段

    func testSlicerSplitsAcrossHoursAndMidnight() {
        let start = date("2026-12-09", hour: 23, minute: 50)
        let end = date("2026-12-10", hour: 1, minute: 5)
        let slices = DwellSlicer.slices(from: start, to: end, calendar: calendar)
        XCTAssertEqual(slices.map(\.day), [20261209, 20261210, 20261210])
        XCTAssertEqual(slices.map(\.hour), [23, 0, 1])
        XCTAssertEqual(slices.map(\.milliseconds), [600_000, 3_600_000, 300_000])
    }

    func testSlicerIgnoresEmptyOrBackwardRanges() {
        let start = date("2026-12-09", hour: 9)
        XCTAssertTrue(DwellSlicer.slices(from: start, to: start, calendar: calendar).isEmpty)
        XCTAssertTrue(DwellSlicer.slices(from: start, to: start.addingTimeInterval(-60), calendar: calendar).isEmpty)
    }

    func testBatchCountsVisitOnlyInStartingHour() {
        var batch = StatsBatch()
        let start = date("2026-12-09", hour: 9, minute: 55)
        batch.add(DwellSegment(app: xcode, start: start, end: start.addingTimeInterval(600), isVisit: true), calendar: calendar)
        batch.add(DwellSegment(app: xcode, start: start.addingTimeInterval(600), end: start.addingTimeInterval(660), isVisit: false), calendar: calendar)
        XCTAssertFalse(batch.isEmpty, "只有停留时长也要落盘")
        XCTAssertEqual(batch.totalCount, 0, "停留时长不算切换次数")
        let nine = batch.dwell[StatsBatch.DwellKey(day: 20261209, hour: 9, bundleID: xcode.bundleID)]
        let ten = batch.dwell[StatsBatch.DwellKey(day: 20261209, hour: 10, bundleID: xcode.bundleID)]
        XCTAssertEqual(nine?.milliseconds, 300_000)
        XCTAssertEqual(nine?.visits, 1)
        XCTAssertEqual(ten?.milliseconds, 360_000)
        XCTAssertEqual(ten?.visits, 0)
        XCTAssertEqual(batch.dwellNames[xcode.bundleID], "Xcode")
    }

    // MARK: 存储

    private func makeStore() throws -> (StatsStore, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("suoying-dwell-tests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("stats.sqlite")
        return (try StatsStore(url: url, mode: .readWrite), url)
    }

    private func dwellBatch(_ segments: [(AppRef, Date, TimeInterval, Bool)]) -> StatsBatch {
        var batch = StatsBatch()
        for (app, start, seconds, visit) in segments {
            batch.add(DwellSegment(app: app, start: start, end: start.addingTimeInterval(seconds), isVisit: visit), calendar: calendar)
        }
        return batch
    }

    func testStoreAccumulatesDwellAndRanksByDuration() throws {
        let (store, _) = try makeStore()
        let monday = date("2026-12-07", hour: 10)
        try store.apply(dwellBatch([(xcode, monday, 3600, true), (safari, monday.addingTimeInterval(3600), 1200, true)]))
        try store.apply(dwellBatch([(xcode, monday.addingTimeInterval(7200), 1800, true)]))
        let period = StatsPeriod(kind: .week, containing: monday, calendar: calendar)
        let dwell = try StatsQuery.dwell(store: store, period: period)
        XCTAssertEqual(dwell.map(\.bundleID), [xcode.bundleID, safari.bundleID])
        XCTAssertEqual(dwell[0].seconds, 5400)
        XCTAssertEqual(dwell[0].visits, 2)
        XCTAssertEqual(dwell[1].name, "Safari", "停留时长也会补 App 名字")
        XCTAssertEqual(try store.totalCount(), 0, "停留时长不进切换次数")
        XCTAssertEqual(try store.dayRange()?.first, 20261207, "已有记录的日期范围包含只有停留时长的日子")
    }

    func testDwellNamesDoNotTouchLastSeen() throws {
        let (store, _) = try makeStore()
        var batch = StatsBatch()
        let seen = date("2026-12-07", hour: 10)
        batch.add(SwitchRecord(date: seen, target: xcode, source: safari, trigger: .commandTab, confirm: .releaseModifier), calendar: calendar)
        try store.apply(batch)
        try store.apply(dwellBatch([(xcode, seen.addingTimeInterval(86_400), 60, true)]))
        let meta = try store.appMeta()
        XCTAssertEqual(meta[xcode.bundleID]?.lastSeen, seen, "last_seen 仍是最后一次被切到的时间")
    }

    func testDeleteCoversDwell() throws {
        let (store, _) = try makeStore()
        try store.apply(dwellBatch([
            (xcode, date("2026-12-01", hour: 9), 600, true),
            (xcode, date("2026-12-08", hour: 9), 600, true),
        ]))
        try store.deleteBefore(day: 20261207)
        XCTAssertEqual(try store.dwellRows(fromDay: 0, toDay: 99_999_999).map(\.day), [20261208])
        try store.deleteAll()
        XCTAssertTrue(try store.dwellRows(fromDay: 0, toDay: 99_999_999).isEmpty)
    }

    /// 旧库（结构版本 1，没有 dwell_hourly）：只读打开时读停留时长返回空、不报错；读写打开时补表并改写版本号，旧数据不动。
    func testMigratesVersionOneDatabase() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("suoying-v1-\(UUID().uuidString).sqlite")
        try makeVersionOneDatabase(at: url)

        let reader = try StatsStore(url: url, mode: .readOnly)
        XCTAssertTrue(try reader.dwellRows(fromDay: 0, toDay: 99_999_999).isEmpty)
        XCTAssertEqual(try reader.dayRange()?.first, 20261207)
        XCTAssertEqual(try reader.setting("schema_version"), "1", "只读打开不迁移")

        let upgraded = try StatsStore(url: url, mode: .readWrite)
        XCTAssertEqual(try upgraded.setting("schema_version"), "2")
        XCTAssertEqual(try upgraded.totalCount(), 5, "旧数据保留")
        try upgraded.apply(dwellBatch([(xcode, date("2026-12-07", hour: 9), 60, true)]))
        XCTAssertEqual(try upgraded.dwellRows(fromDay: 0, toDay: 99_999_999).count, 1)
    }

    /// 按 1e2c133 时的结构建一份旧库（只建表、写一行切换次数）。
    private func makeVersionOneDatabase(at url: URL) throws {
        var db: OpaquePointer?
        guard sqlite3_open(url.path, &db) == SQLITE_OK else { throw XCTSkip("无法创建临时数据库") }
        defer { sqlite3_close(db) }
        let sql = """
        CREATE TABLE hourly(day INTEGER NOT NULL, hour INTEGER NOT NULL, bundle TEXT NOT NULL,
            "trigger" INTEGER NOT NULL, confirm INTEGER NOT NULL, same_app INTEGER NOT NULL, count INTEGER NOT NULL,
            PRIMARY KEY(day, hour, bundle, "trigger", confirm, same_app)) WITHOUT ROWID;
        CREATE TABLE pair_daily(day INTEGER NOT NULL, from_bundle TEXT NOT NULL, to_bundle TEXT NOT NULL, count INTEGER NOT NULL,
            PRIMARY KEY(day, from_bundle, to_bundle)) WITHOUT ROWID;
        CREATE TABLE app_meta(bundle TEXT PRIMARY KEY, name TEXT NOT NULL, last_seen INTEGER NOT NULL);
        CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL);
        CREATE TABLE pause_log(started_at INTEGER NOT NULL, ended_at INTEGER);
        INSERT INTO hourly VALUES(20261207, 9, 'com.apple.dt.Xcode', 0, 0, 0, 5);
        INSERT INTO settings VALUES('schema_version', '1');
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
    }

    func testDwellCSV() {
        let rows = [DwellRow(day: 20261209, hour: 9, bundleID: "x.y", milliseconds: 90_500, visits: 2)]
        let csv = StatsExport.dwellCSV(rows: rows, names: ["x.y": "A, B"], calendar: calendar)
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}日期,小时,App,Bundle ID,停留秒数,切入次数"))
        XCTAssertTrue(csv.contains("2026-12-09,09:00,\"A, B\",x.y,90.5,2"))
    }

    func testDwellFormat() {
        XCTAssertEqual(DwellFormat.text(milliseconds: 62_160_000), "17 小时 16 分")
        XCTAssertEqual(DwellFormat.text(milliseconds: 7_200_000), "2 小时")
        XCTAssertEqual(DwellFormat.text(milliseconds: 1_320_000 + 59_000), "22 分", "分钟向下取整")
        XCTAssertEqual(DwellFormat.text(milliseconds: 45_000), "45 秒")
        XCTAssertEqual(DwellFormat.text(milliseconds: 300), "不到 1 秒")
    }

    // MARK: ① 分方向的 App 对

    func testPairGroupsKeepDirectionsAndSortByLargerDirection() {
        let pairs = [
            PairRow(day: 20261207, fromBundleID: xcode.bundleID, toBundleID: terminal.bundleID, count: 200),
            PairRow(day: 20261208, fromBundleID: xcode.bundleID, toBundleID: terminal.bundleID, count: 14),
            PairRow(day: 20261207, fromBundleID: terminal.bundleID, toBundleID: xcode.bundleID, count: 198),
            PairRow(day: 20261207, fromBundleID: safari.bundleID, toBundleID: xcode.bundleID, count: 142),
            PairRow(day: 20261207, fromBundleID: xcode.bundleID, toBundleID: safari.bundleID, count: 155),
            PairRow(day: 20261207, fromBundleID: xcode.bundleID, toBundleID: xcode.bundleID, count: 99),
            PairRow(day: 20261207, fromBundleID: vault.bundleID, toBundleID: safari.bundleID, count: 300),
        ]
        let names = [xcode.bundleID: "Xcode", terminal.bundleID: "终端", safari.bundleID: "Safari"]
        let groups = PairGroupAggregator.groups(pairs: pairs, names: names)
        XCTAssertEqual(groups.count, 4, "同一个 App 内的窗口切换单独一组")
        // 1Password → Safari 300 次，反方向 0 次：仍然两行。
        XCTAssertEqual(groups[0].rows.map(\.count), [300, 0])
        XCTAssertEqual(groups[0].rows[1].from, safari)
        // Xcode → 终端 两天合计 214，终端 → Xcode 198：分开计数，较大的方向在前。
        XCTAssertEqual(groups[1].rows.map { "\($0.from.name)→\($0.to.name) \($0.count)" }, ["Xcode→终端 214", "终端→Xcode 198"])
        XCTAssertEqual(groups[2].rows.map(\.count), [155, 142])
        XCTAssertEqual(groups[2].rows[0].from, xcode)
        // Xcode → Xcode 99 次：一行，按次数排在第 4。
        XCTAssertEqual(groups[3].rows.count, 1)
        XCTAssertTrue(groups[3].isSameApp)
        XCTAssertEqual(groups[3].rows[0].from, xcode)
        XCTAssertEqual(groups[3].rows[0].to, xcode)
        XCTAssertEqual(groups[3].rows[0].count, 99)
        XCTAssertFalse(groups[1].isSameApp)
        XCTAssertEqual(PairGroupAggregator.groups(pairs: pairs, names: names, limit: 2).count, 2)
    }

    func testSameAppGroupRanksByItsCount() {
        let pairs = [
            PairRow(day: 1, fromBundleID: "a", toBundleID: "a", count: 50),
            PairRow(day: 1, fromBundleID: "a", toBundleID: "b", count: 20),
            PairRow(day: 1, fromBundleID: "b", toBundleID: "a", count: 30),
        ]
        let groups = PairGroupAggregator.groups(pairs: pairs, names: [:])
        XCTAssertEqual(groups.map(\.id), ["a", "a|b"], "a → a 50 次排在 a ⇄ b（较大方向 30）前面")
        XCTAssertEqual(groups[1].rows.map(\.count), [30, 20])
    }

    func testPairGroupTieBreaksByTotal() {
        let pairs = [
            PairRow(day: 1, fromBundleID: "a", toBundleID: "b", count: 10),
            PairRow(day: 1, fromBundleID: "c", toBundleID: "d", count: 10),
            PairRow(day: 1, fromBundleID: "d", toBundleID: "c", count: 4),
        ]
        let groups = PairGroupAggregator.groups(pairs: pairs, names: [:])
        XCTAssertEqual(groups.map(\.id), ["c|d", "a|b"], "较大方向一样时按两个方向的合计排")
    }

    // MARK: ③ 单个 App 的一天

    func testDaySwitchesIncludesSameAppAndFallsBackToTopApp() {
        func row(_ hour: Int, _ bundle: String, sameApp: Bool = false, _ count: Int) -> HourlyRow {
            HourlyRow(day: 20261209, hour: hour, bundleID: bundle, trigger: .commandTab, confirm: .releaseModifier, sameApp: sameApp, count: count)
        }
        let rows = [
            row(9, xcode.bundleID, 3), row(10, xcode.bundleID, 14), row(10, xcode.bundleID, sameApp: true, 50),
            row(11, safari.bundleID, 5), row(12, terminal.bundleID, sameApp: true, 9),
            HourlyRow(day: 20261208, hour: 9, bundleID: safari.bundleID, trigger: .commandTab, confirm: .releaseModifier, sameApp: false, count: 99),
        ]
        let names = [xcode.bundleID: "Xcode"]
        let top = DaySwitches.make(rows: rows, dayKey: 20261209, preferred: nil, names: names)
        XCTAssertEqual(top.apps.map(\.bundleID), [xcode.bundleID, terminal.bundleID, safari.bundleID], "只有 App 内切换窗口的也进候选")
        XCTAssertEqual(top.bundleID, xcode.bundleID)
        XCTAssertEqual(top.hours[9], 3)
        XCTAssertEqual(top.hours[10], 64, "App 内切换窗口也算")
        XCTAssertEqual(top.total, 67)
        let chosen = DaySwitches.make(rows: rows, dayKey: 20261209, preferred: safari.bundleID, names: names)
        XCTAssertEqual(chosen.bundleID, safari.bundleID)
        XCTAssertEqual(chosen.total, 5, "别的日子不算")
        let sameAppOnly = DaySwitches.make(rows: rows, dayKey: 20261209, preferred: terminal.bundleID, names: names)
        XCTAssertEqual(sameAppOnly.bundleID, terminal.bundleID)
        XCTAssertEqual(sameAppOnly.hours[12], 9)
        let missing = DaySwitches.make(rows: rows, dayKey: 20261209, preferred: vault.bundleID, names: names)
        XCTAssertEqual(missing.bundleID, xcode.bundleID, "选中的 App 当天没有记录时用当天最多的")
        let empty = DaySwitches.make(rows: rows, dayKey: 20261201, preferred: xcode.bundleID, names: names)
        XCTAssertNil(empty.bundleID)
        XCTAssertEqual(empty.hours, Array(repeating: 0, count: 24))
    }

    func testBreakdownsQueryAndJSON() throws {
        let (store, _) = try makeStore()
        var batch = StatsBatch()
        let day = date("2026-12-09", hour: 10)
        for _ in 0..<3 {
            batch.add(SwitchRecord(date: day, target: terminal, source: xcode, trigger: .commandTab, confirm: .releaseModifier), calendar: calendar)
        }
        batch.add(SwitchRecord(date: day, target: xcode, source: terminal, trigger: .commandTab, confirm: .releaseModifier), calendar: calendar)
        batch.add(DwellSegment(app: xcode, start: day, end: day.addingTimeInterval(1800), isVisit: true), calendar: calendar)
        try store.apply(batch)
        let period = StatsPeriod(kind: .week, containing: day, calendar: calendar)
        let data = try StatsQuery.breakdowns(store: store, period: period, day: day, preferredApp: xcode.bundleID, pairLimit: 4)
        XCTAssertEqual(data.pairGroups.first?.rows.map(\.count), [3, 1])
        XCTAssertEqual(data.dwell.first?.seconds, 1800)
        XCTAssertEqual(data.day.bundleID, xcode.bundleID)
        XCTAssertEqual(data.day.hours[10], 1)

        let report = try StatsQuery.report(store: store, period: period, now: day)
        let text = StatsExport.json(report, top: nil, compare: false, pausedRanges: [],
                                    pairGroups: data.pairGroups, dwell: data.dwell).render(pretty: true)
        let object = try JSONSerialization.jsonObject(with: Data(text.utf8)) as! [String: Any]
        let directed = object["directed_pairs"] as! [[String: Any]]
        let directions = directed[0]["directions"] as! [[String: Any]]
        XCTAssertEqual(directions[0]["from"] as? String, xcode.bundleID)
        XCTAssertEqual(directions[0]["count"] as? Int, 3)
        let dwell = object["dwell"] as! [[String: Any]]
        XCTAssertEqual(dwell[0]["seconds"] as? Int, 1800)
        XCTAssertEqual(dwell[0]["visits"] as? Int, 1)
        XCTAssertNotNil(object["top_pairs"], "旧字段保留，兼容已有脚本")
        XCTAssertTrue(text.hasPrefix("{\n  \"schema_version\": 1"))
    }
}
