import Foundation

/// 某个 App 在一个周期里的次数。
public struct AppCount: Equatable, Identifiable, Sendable {
    public let bundleID: String
    public let name: String
    public let count: Int
    /// 0…1。
    public let share: Double
    /// 上一周期（同期）的次数；没有对比数据时为 nil。
    public let previousCount: Int?

    public var id: String { bundleID }

    /// 与上期相比的变化比例，上期为 0 时为 nil（界面显示「新」）。
    public var change: Double? {
        guard let previousCount, previousCount > 0 else { return nil }
        return Double(count - previousCount) / Double(previousCount)
    }
}

/// 一根柱子（天视图是一小时，周 / 月视图是一天）。
public struct StatsBucket: Equatable, Identifiable, Sendable {
    public let index: Int
    public let start: Date
    public let total: Int
    public let perApp: [String: Int]
    public var id: Int { index }
}

/// 两个 App 之间来回切换的次数（不分方向）。`first == second` 时是同一个 App 内的窗口切换（a → a）。
public struct PairCount: Equatable, Identifiable, Sendable {
    public let first: AppRef
    public let second: AppRef
    public let count: Int
    public var id: String { first.bundleID + "|" + second.bundleID }
    /// 同一个 App 内的窗口切换。
    public var isSameApp: Bool { first.bundleID == second.bundleID }
}

/// 一个周期的全部统计，界面与命令行都从这里取数。
public struct StatsReport: Equatable, Sendable {
    public let period: StatsPeriod
    public let generatedAt: Date
    /// 只看某个 App 时非空。
    public let appFilter: String?
    public let total: Int
    public let sameAppCount: Int
    public let elapsedDays: Int
    public let previousTotal: Int
    /// 上一周期是否只取了同期。
    public let previousIsPartial: Bool
    public let apps: [AppCount]
    public let buckets: [StatsBucket]
    /// 0…23 时，每小时合计。
    public let hours: [Int]
    /// 7 × 24，行 0 = 周一。
    public let heat: [[Int]]
    public let triggers: [SwitchTrigger: Int]
    public let confirms: [SwitchConfirm: Int]
    public let pairs: [PairCount]
    /// 只看某个 App 时：从哪些 App 切来、切往哪些 App。
    public let sources: [AppCount]
    public let destinations: [AppCount]
    /// 周期内全部切换（不受 appFilter 影响），算 App 占比用。
    public let grandTotal: Int

    public var dailyAverage: Double {
        elapsedDays > 0 ? Double(total) / Double(elapsedDays) : 0
    }

    public var change: Double? {
        guard previousTotal > 0 else { return nil }
        return Double(total - previousTotal) / Double(previousTotal)
    }

    public var isEmpty: Bool { total == 0 }

    public var topApp: AppCount? { apps.first }

    /// 最忙的一根柱子（周视图里的「最忙一天」）。
    public var busiestBucket: StatsBucket? {
        buckets.filter { $0.total > 0 }.max { $0.total < $1.total }
    }

    /// 热力图里最忙的格子：(周几 0 = 周一, 小时, 次数)。
    public var peak: (weekday: Int, hour: Int, count: Int)? {
        var best: (Int, Int, Int)?
        for (w, row) in heat.enumerated() {
            for (h, value) in row.enumerated() where value > 0 && value > (best?.2 ?? 0) {
                best = (w, h, value)
            }
        }
        return best.map { (weekday: $0.0, hour: $0.1, count: $0.2) }
    }

    /// 比较的字段与拆分前相同：周期、筛选、总数、排行、柱子、上期总数、热力图、触发 / 确认方式、App 对、来源去向。
    public static func == (lhs: StatsReport, rhs: StatsReport) -> Bool {
        lhs.sameTotals(as: rhs) && lhs.sameBreakdowns(as: rhs)
    }

    private func sameTotals(as other: StatsReport) -> Bool {
        period == other.period && appFilter == other.appFilter && total == other.total
            && apps == other.apps && buckets == other.buckets && previousTotal == other.previousTotal
    }

    private func sameBreakdowns(as other: StatsReport) -> Bool {
        heat == other.heat && triggers == other.triggers && confirms == other.confirms
            && pairs == other.pairs && sources == other.sources && destinations == other.destinations
    }
}

/// 把数据库里的行聚合成 `StatsReport`。纯函数。
///
/// 各部分拆在下面的小函数里（圈复杂度不超过 10），算法与拆分前一致。
public enum StatsAggregator {
    public static func report(
        period: StatsPeriod,
        now: Date,
        rows: [HourlyRow],
        previousRows: [HourlyRow],
        pairs: [PairRow],
        names: [String: String],
        appFilter: String? = nil,
        topPairs: Int = 3
    ) -> StatsReport {
        let cutoff = period.comparableCutoff(now: now)
        let comparablePrevious = comparableRows(previousRows, cutoff: cutoff)
        let grandTotal = sum(rows)
        let selected = filtered(rows, appFilter)
        let previousSelected = filtered(comparablePrevious, appFilter)
        var distribution = Distribution(period: period)
        for row in selected { distribution.add(row) }
        let flows = Flows(pairs: pairs, appFilter: appFilter, names: names)

        return StatsReport(
            period: period,
            generatedAt: now,
            appFilter: appFilter,
            total: sum(selected),
            sameAppCount: distribution.sameApp,
            elapsedDays: period.elapsedDays(now: now),
            previousTotal: sum(previousSelected),
            previousIsPartial: cutoff != nil,
            apps: ranking(rows: rows, previous: comparablePrevious, grandTotal: grandTotal, names: names),
            buckets: distribution.buckets,
            hours: distribution.hours,
            heat: distribution.heat,
            triggers: distribution.triggers,
            confirms: distribution.confirms,
            pairs: Array(flows.pairs.prefix(topPairs)),
            sources: Array(flows.sources.prefix(3)),
            destinations: Array(flows.destinations.prefix(3)),
            grandTotal: grandTotal
        )
    }

    // MARK: 拆出来的各部分

    /// 当前周期没过完时，上一周期只取同期（截到对应那一天的当前小时，含）。
    static func comparableRows(_ rows: [HourlyRow], cutoff: (dayKey: Int, hour: Int)?) -> [HourlyRow] {
        guard let cutoff else { return rows }
        return rows.filter { row in
            row.day < cutoff.dayKey || (row.day == cutoff.dayKey && row.hour <= cutoff.hour)
        }
    }

    static func filtered(_ rows: [HourlyRow], _ appFilter: String?) -> [HourlyRow] {
        appFilter.map { id in rows.filter { $0.bundleID == id } } ?? rows
    }

    static func sum(_ rows: [HourlyRow]) -> Int {
        rows.reduce(0) { $0 + $1.count }
    }

    static func perApp(_ rows: [HourlyRow]) -> [String: Int] {
        var totals: [String: Int] = [:]
        for row in rows { totals[row.bundleID, default: 0] += row.count }
        return totals
    }

    /// 排行：全部 App（不受 appFilter 影响），按次数降序、同数按名称。
    static func ranking(rows: [HourlyRow], previous: [HourlyRow], grandTotal: Int, names: [String: String]) -> [AppCount] {
        let previousPerApp = perApp(previous)
        return perApp(rows).map { id, count in
            AppCount(
                bundleID: id, name: StatsNames.display(id, names), count: count,
                share: grandTotal > 0 ? Double(count) / Double(grandTotal) : 0,
                previousCount: previousPerApp[id] ?? 0
            )
        }
        .sorted(by: countThenName)
    }

    static func countThenName(_ lhs: AppCount, _ rhs: AppCount) -> Bool {
        lhs.count != rhs.count ? lhs.count > rhs.count : lhs.name < rhs.name
    }

    /// 柱子、每小时合计、热力图、触发 / 确认方式、同应用切窗次数。
    struct Distribution {
        let period: StatsPeriod
        var bucketTotals: [Int]
        var bucketApps: [[String: Int]]
        var hours = Array(repeating: 0, count: 24)
        var heat = Array(repeating: Array(repeating: 0, count: 24), count: 7)
        var triggers: [SwitchTrigger: Int] = [:]
        var confirms: [SwitchConfirm: Int] = [:]
        var sameApp = 0
        private var weekdayCache: [Int: Int] = [:]

        init(period: StatsPeriod) {
            self.period = period
            bucketTotals = Array(repeating: 0, count: period.bucketCount)
            bucketApps = Array(repeating: [String: Int](), count: period.bucketCount)
        }

        mutating func add(_ row: HourlyRow) {
            if let index = period.bucket(day: row.day, hour: row.hour), index < bucketTotals.count {
                bucketTotals[index] += row.count
                bucketApps[index][row.bundleID, default: 0] += row.count
            }
            if (0..<24).contains(row.hour) {
                hours[row.hour] += row.count
                heat[weekday(of: row.day)][row.hour] += row.count
            }
            triggers[row.trigger, default: 0] += row.count
            confirms[row.confirm, default: 0] += row.count
            if row.sameApp { sameApp += row.count }
        }

        /// 0 = 周一。
        private mutating func weekday(of day: Int) -> Int {
            if let cached = weekdayCache[day] { return cached }
            let calendar = period.calendar
            let date = DayKey.date(day, calendar: calendar) ?? period.start
            let weekday = (calendar.component(.weekday, from: date) + 5) % 7
            weekdayCache[day] = weekday
            return weekday
        }

        var buckets: [StatsBucket] {
            let dayStarts = period.days
            return (0..<period.bucketCount).map { index in
                StatsBucket(index: index, start: bucketStart(index, dayStarts: dayStarts),
                            total: bucketTotals[index], perApp: bucketApps[index])
            }
        }

        private func bucketStart(_ index: Int, dayStarts: [Date]) -> Date {
            guard period.kind == .day else { return dayStarts[index] }
            return period.calendar.date(byAdding: .hour, value: index, to: period.start) ?? period.start
        }
    }

    /// 最常往返（不分方向，`top_pairs` 用）；只看某个 App 时还有它的来源与去向。
    /// 同一个 App 内的窗口切换（a → a）也算：在往返里是一组 a|a；只看 a 时，它既是来源也是去向，两边各列一次（同一批次数）。
    struct Flows {
        private(set) var pairs: [PairCount] = []
        private(set) var sources: [AppCount] = []
        private(set) var destinations: [AppCount] = []

        init(pairs rows: [PairRow], appFilter: String?, names: [String: String]) {
            var pairTotals: [String: (String, String, Int)] = [:]
            var sourceTotals: [String: Int] = [:]
            var destinationTotals: [String: Int] = [:]
            for pair in rows {
                let a = min(pair.fromBundleID, pair.toBundleID)
                let b = max(pair.fromBundleID, pair.toBundleID)
                let key = a + "|" + b
                pairTotals[key] = (a, b, (pairTotals[key]?.2 ?? 0) + pair.count)
                guard let appFilter else { continue }
                if pair.toBundleID == appFilter { sourceTotals[pair.fromBundleID, default: 0] += pair.count }
                if pair.fromBundleID == appFilter { destinationTotals[pair.toBundleID, default: 0] += pair.count }
            }
            pairs = Self.pairCounts(pairTotals, appFilter: appFilter, names: names)
            sources = Self.ranked(sourceTotals, names: names)
            destinations = Self.ranked(destinationTotals, names: names)
        }

        private static func pairCounts(
            _ totals: [String: (String, String, Int)], appFilter: String?, names: [String: String]
        ) -> [PairCount] {
            totals.values
                .filter { appFilter == nil || $0.0 == appFilter || $0.1 == appFilter }
                .map { PairCount(
                    first: AppRef(bundleID: $0.0, name: StatsNames.display($0.0, names)),
                    second: AppRef(bundleID: $0.1, name: StatsNames.display($0.1, names)), count: $0.2
                ) }
                .sorted { $0.count != $1.count ? $0.count > $1.count : $0.id < $1.id }
        }

        private static func ranked(_ totals: [String: Int], names: [String: String]) -> [AppCount] {
            let sum = totals.values.reduce(0, +)
            return totals.map {
                AppCount(bundleID: $0.key, name: StatsNames.display($0.key, names), count: $0.value,
                         share: sum > 0 ? Double($0.value) / Double(sum) : 0, previousCount: nil)
            }
            .sorted(by: StatsAggregator.countThenName)
        }
    }
}

/// 从数据库取一个周期的报告。App 与命令行共用，保证数字一致。
public enum StatsQuery {
    public static func report(
        store: StatsStore, period: StatsPeriod, now: Date = Date(), appFilter: String? = nil
    ) throws -> StatsReport {
        let previous = period.previous
        let rows = try store.hourlyRows(fromDay: period.firstDayKey, toDay: period.lastDayKey)
        let previousRows = try store.hourlyRows(fromDay: previous.firstDayKey, toDay: previous.lastDayKey)
        let pairs = try store.pairRows(fromDay: period.firstDayKey, toDay: period.lastDayKey)
        let names = try store.appMeta().mapValues(\.name)
        return StatsAggregator.report(
            period: period, now: now, rows: rows, previousRows: previousRows,
            pairs: pairs, names: names, appFilter: appFilter
        )
    }
}
