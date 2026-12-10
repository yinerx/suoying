import XCTest
@testable import SwitcherCore

final class StatsTests: XCTestCase {
    private let calendar = StatsPeriod.standardCalendar(timeZone: TimeZone(identifier: "Asia/Shanghai")!)

    private func date(_ text: String, hour: Int = 12, minute: Int = 0) -> Date {
        let parts = text.split(separator: "-").map { Int($0)! }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: hour, minute: minute))!
    }

    private let chrome = AppRef(bundleID: "com.google.Chrome", name: "Google Chrome")
    private let cursor = AppRef(bundleID: "com.todesktop.cursor", name: "Cursor")
    private let wechat = AppRef(bundleID: "com.tencent.xinWeChat", name: "微信")

    // MARK: 周期

    func testWeekStartsOnMonday() {
        // 2026-12-07 是周一。
        let period = StatsPeriod(kind: .week, containing: date("2026-12-09"), calendar: calendar)
        XCTAssertEqual(DayKey.make(period.start, calendar: calendar), 20261207)
        XCTAssertEqual(period.days.count, 7)
        XCTAssertEqual(period.lastDayKey, 20261213)
        XCTAssertEqual(period.previous.firstDayKey, 20261130)
    }

    func testMonthAndDayPeriods() {
        let month = StatsPeriod(kind: .month, containing: date("2026-02-10"), calendar: calendar)
        XCTAssertEqual(month.days.count, 28)
        XCTAssertEqual(month.firstDayKey, 20260201)
        XCTAssertEqual(month.next.firstDayKey, 20260301)
        let day = StatsPeriod(kind: .day, containing: date("2026-12-07", hour: 23), calendar: calendar)
        XCTAssertEqual(day.bucketCount, 24)
        XCTAssertEqual(day.firstDayKey, day.lastDayKey)
    }

    func testElapsedDaysAndComparableCutoff() {
        let now = date("2026-12-09", hour: 15)
        let week = StatsPeriod(kind: .week, containing: now, calendar: calendar)
        XCTAssertEqual(week.elapsedDays(now: now), 3)
        let cutoff = week.comparableCutoff(now: now)
        XCTAssertEqual(cutoff?.dayKey, 20261202)
        XCTAssertEqual(cutoff?.hour, 15, "同期截到上周三的同一小时")
        XCTAssertNil(week.previous.comparableCutoff(now: now), "过去的周期整段对比")
        XCTAssertEqual(week.previous.elapsedDays(now: now), 7)
        let day = StatsPeriod(kind: .day, containing: now, calendar: calendar)
        XCTAssertEqual(day.comparableCutoff(now: now)?.dayKey, 20261208)
        XCTAssertEqual(day.comparableCutoff(now: now)?.hour, 15)
    }

    func testParseDate() {
        XCTAssertNotNil(StatsPeriod.parseDate("2026-12-07", calendar: calendar))
        XCTAssertNil(StatsPeriod.parseDate("2026-02-30", calendar: calendar))
        XCTAssertNil(StatsPeriod.parseDate("12/07", calendar: calendar))
    }

    // MARK: 计数口径

    func testCountingPolicy() {
        let record = SwitchRecord(date: Date(), target: chrome, source: cursor, trigger: .commandTab, confirm: .releaseModifier)
        XCTAssertTrue(SwitchCountingPolicy.shouldCount(record, chosenIsFrontWindow: false, paused: false, excluded: []))
        XCTAssertFalse(SwitchCountingPolicy.shouldCount(record, chosenIsFrontWindow: true, paused: false, excluded: []), "切到原本最前的窗口不算")
        XCTAssertFalse(SwitchCountingPolicy.shouldCount(record, chosenIsFrontWindow: false, paused: true, excluded: []))
        XCTAssertFalse(SwitchCountingPolicy.shouldCount(record, chosenIsFrontWindow: false, paused: false, excluded: [chrome.bundleID]))
        XCTAssertFalse(SwitchCountingPolicy.shouldCount(record, chosenIsFrontWindow: false, paused: false, excluded: [cursor.bundleID]), "排除的 App 作为来源也不记")
    }

    func testBatchAggregatesByHour() {
        var batch = StatsBatch()
        let base = date("2026-12-07", hour: 10, minute: 5)
        batch.add(SwitchRecord(date: base, target: chrome, source: cursor, trigger: .commandTab, confirm: .releaseModifier), calendar: calendar)
        batch.add(SwitchRecord(date: base.addingTimeInterval(600), target: chrome, source: cursor, trigger: .commandTab, confirm: .releaseModifier), calendar: calendar)
        batch.add(SwitchRecord(date: base, target: chrome, source: chrome, trigger: .commandBacktick, confirm: .enterKey), calendar: calendar)
        XCTAssertEqual(batch.totalCount, 3)
        XCTAssertEqual(batch.hourly.count, 2)
        XCTAssertEqual(batch.pairs.count, 2)
        XCTAssertTrue(batch.hourly.keys.contains { $0.sameApp && $0.trigger == .commandBacktick })
        XCTAssertNotNil(
            batch.pairs.keys.first { $0.from == chrome.bundleID && $0.to == chrome.bundleID },
            "App 内切换窗口同时记进 pair_daily 的 a → a（统计页 ① 用）"
        )
    }

    // MARK: 数据库 + 聚合

    private func makeStore() throws -> (StatsStore, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("suoying-tests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("stats.sqlite")
        return (try StatsStore(url: url, mode: .readWrite), url)
    }

    private func seed(_ store: StatsStore) throws {
        var batch = StatsBatch()
        func add(_ day: String, _ hour: Int, _ target: AppRef, _ source: AppRef, _ n: Int, trigger: SwitchTrigger = .commandTab) {
            for _ in 0..<n {
                batch.add(SwitchRecord(date: date(day, hour: hour), target: target, source: source, trigger: trigger, confirm: .releaseModifier), calendar: calendar)
            }
        }
        // 本周（12-07 周一起）
        add("2026-12-07", 9, chrome, cursor, 5)
        add("2026-12-07", 10, cursor, chrome, 4)
        add("2026-12-08", 15, chrome, wechat, 3)
        add("2026-12-08", 15, wechat, chrome, 2, trigger: .commandShiftTab)
        add("2026-12-09", 11, cursor, cursor, 2, trigger: .commandBacktick)
        // 上周
        add("2026-11-30", 9, chrome, cursor, 4)
        add("2026-12-01", 9, cursor, chrome, 2)
        add("2026-12-05", 9, cursor, chrome, 10)
        try store.apply(batch)
    }

    func testStoreRoundTripAndReport() throws {
        let (store, url) = try makeStore()
        try seed(store)
        let now = date("2026-12-09", hour: 16)
        let period = StatsPeriod(kind: .week, containing: now, calendar: calendar)
        let report = try StatsQuery.report(store: store, period: period, now: now)
        XCTAssertEqual(report.total, 16)
        XCTAssertEqual(report.apps.map(\.bundleID), [chrome.bundleID, cursor.bundleID, wechat.bundleID])
        XCTAssertEqual(report.apps[0].count, 8)
        XCTAssertEqual(report.apps[0].share, 0.5, accuracy: 0.0001)
        XCTAssertEqual(report.elapsedDays, 3)
        XCTAssertEqual(report.dailyAverage, 16.0 / 3, accuracy: 0.001)
        // 上周同期只取周一到周三：4 + 2 = 6，周六的 10 次不算。
        XCTAssertEqual(report.previousTotal, 6)
        XCTAssertTrue(report.previousIsPartial)
        XCTAssertEqual(report.change!, 10.0 / 6, accuracy: 0.0001)
        XCTAssertEqual(report.sameAppCount, 2)
        XCTAssertEqual(report.triggers[.commandShiftTab], 2)
        XCTAssertEqual(report.triggers[.commandBacktick], 2)
        XCTAssertEqual(report.buckets.map(\.total), [9, 5, 2, 0, 0, 0, 0])
        XCTAssertEqual(report.busiestBucket?.index, 0)
        XCTAssertEqual(report.hours[15], 5)
        XCTAssertEqual(report.heat[1][15], 5, "周二 15 时")
        XCTAssertEqual(report.peak?.weekday, 0, "并列时取先出现的格子（周一 9 时）")
        // 最常往返：Chrome ⇄ Cursor 9 次（不分方向），Chrome ⇄ 微信 5 次，Cursor 内切换窗口 2 次（a → a 也算）
        XCTAssertEqual(report.pairs.map(\.count), [9, 5, 2])
        XCTAssertFalse(report.pairs[0].isSameApp)
        XCTAssertTrue(report.pairs[2].isSameApp)
        XCTAssertEqual(report.pairs[2].first, report.pairs[2].second)
        XCTAssertEqual(report.pairs[2].first.bundleID, cursor.bundleID)
        XCTAssertEqual(report.apps.first { $0.bundleID == wechat.bundleID }?.name, "微信")

        // 只读打开能读到同样的数字（命令行工具的路径）。
        let reader = try StatsStore(url: url, mode: .readOnly)
        let again = try StatsQuery.report(store: reader, period: period, now: now)
        XCTAssertEqual(again.total, report.total)
        XCTAssertEqual(again.apps, report.apps)
    }

    func testAppFilterSourcesAndDestinations() throws {
        let (store, _) = try makeStore()
        try seed(store)
        let now = date("2026-12-09", hour: 16)
        let period = StatsPeriod(kind: .week, containing: now, calendar: calendar)
        let report = try StatsQuery.report(store: store, period: period, now: now, appFilter: chrome.bundleID)
        XCTAssertEqual(report.total, 8)
        XCTAssertEqual(report.grandTotal, 16)
        XCTAssertEqual(report.sources.map(\.bundleID), [cursor.bundleID, wechat.bundleID])
        XCTAssertEqual(report.destinations.map(\.bundleID), [cursor.bundleID, wechat.bundleID])
        XCTAssertEqual(report.previousTotal, 4)
    }

    /// a → a（同一个 App 内的窗口切换）既是来源也是去向，两边都列；只看这个 App 的往返里也有 a|a。
    func testSameAppAppearsInSourcesDestinationsAndTopPairs() throws {
        let (store, _) = try makeStore()
        try seed(store)
        let now = date("2026-12-09", hour: 16)
        let period = StatsPeriod(kind: .week, containing: now, calendar: calendar)
        let report = try StatsQuery.report(store: store, period: period, now: now, appFilter: cursor.bundleID)
        // 切到 Cursor：从 Chrome 4 次、Cursor 内 2 次；从 Cursor 切走：到 Chrome 5 次、Cursor 内 2 次。
        XCTAssertEqual(report.sources.map(\.bundleID), [chrome.bundleID, cursor.bundleID])
        XCTAssertEqual(report.sources.map(\.count), [4, 2])
        XCTAssertEqual(report.destinations.map(\.bundleID), [chrome.bundleID, cursor.bundleID])
        XCTAssertEqual(report.destinations.map(\.count), [5, 2])
        XCTAssertEqual(report.sources[1].share, 2.0 / 6, accuracy: 0.0001)
        XCTAssertEqual(report.pairs.map(\.id), ["com.google.Chrome|com.todesktop.cursor", "com.todesktop.cursor|com.todesktop.cursor"])

        let text = StatsExport.json(report, top: nil, compare: false, pausedRanges: []).render(pretty: false)
        XCTAssertTrue(text.contains("{\"apps\":[\"com.todesktop.cursor\",\"com.todesktop.cursor\"],\"names\":[\"Cursor\",\"Cursor\"],\"count\":2}"))
        XCTAssertTrue(text.contains("\"from_apps\":[{\"bundle_id\":\"com.google.Chrome\""))
        XCTAssertTrue(text.contains("{\"bundle_id\":\"com.todesktop.cursor\",\"name\":\"Cursor\",\"count\":2,"))
    }

    func testUpsertAccumulatesAndDeleteBefore() throws {
        let (store, _) = try makeStore()
        try seed(store)
        try seed(store)
        XCTAssertEqual(try store.totalCount(), 64)
        try store.deleteBefore(day: 20261207)
        XCTAssertEqual(try store.totalCount(), 32)
        XCTAssertEqual(try store.dayRange()?.first, 20261207)
        try store.deleteAll()
        XCTAssertEqual(try store.totalCount(), 0)
        XCTAssertNil(try store.dayRange())
    }

    func testPauseLog() throws {
        let (store, _) = try makeStore()
        let start = date("2026-12-07", hour: 9)
        try store.notePause(true, at: start)
        try store.notePause(true, at: start.addingTimeInterval(60))
        XCTAssertEqual(try store.setting("paused"), "1")
        XCTAssertEqual(try store.pauseRanges().count, 1)
        try store.notePause(false, at: start.addingTimeInterval(3600))
        let ranges = try store.pauseRanges()
        XCTAssertEqual(ranges.count, 1)
        XCTAssertEqual(ranges[0].end, start.addingTimeInterval(3600))
        XCTAssertEqual(try store.setting("paused"), "0")
    }

    func testReadOnlyOpenOfMissingDatabaseThrows() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("missing-\(UUID().uuidString).sqlite")
        XCTAssertThrowsError(try StatsStore(url: url, mode: .readOnly))
    }

    // MARK: 导出

    func testJSONOutput() throws {
        let (store, _) = try makeStore()
        try seed(store)
        let now = date("2026-12-09", hour: 16)
        let period = StatsPeriod(kind: .week, containing: now, calendar: calendar)
        let report = try StatsQuery.report(store: store, period: period, now: now)
        let text = StatsExport.json(report, top: 2, compare: false, pausedRanges: []).render(pretty: true)
        let object = try JSONSerialization.jsonObject(with: Data(text.utf8)) as! [String: Any]
        XCTAssertEqual(object["schema_version"] as? Int, 1)
        XCTAssertEqual(object["total"] as? Int, 16)
        XCTAssertEqual((object["top_apps"] as? [[String: Any]])?.count, 2)
        let periodObject = object["period"] as! [String: Any]
        XCTAssertEqual(periodObject["start"] as? String, "2026-12-07T00:00:00+08:00")
        XCTAssertEqual(periodObject["end"] as? String, "2026-12-14T00:00:00+08:00")
        XCTAssertTrue(text.hasPrefix("{\n  \"schema_version\": 1"), "键顺序与文档一致")
        XCTAssertEqual(JSONValue.double(0.27777, places: 3).render(pretty: false), "0.278")
        XCTAssertEqual(JSONValue.double(420.0, places: 1).render(pretty: false), "420")
        XCTAssertEqual(JSONValue.string("a\"b\n").render(pretty: false), "\"a\\\"b\\n\"")
    }

    func testCSVHasBOMAndEscapes() {
        let rows = [HourlyRow(day: 20261207, hour: 9, bundleID: "x.y", trigger: .commandTab, confirm: .mouseClick, sameApp: false, count: 3)]
        let csv = StatsExport.detailCSV(rows: rows, names: ["x.y": "A, \"B\""], calendar: calendar)
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}日期,小时,App"))
        XCTAssertTrue(csv.contains("2026-12-07,09:00,\"A, \"\"B\"\"\",x.y,⌘Tab,鼠标点击,否,3"))
    }
}
