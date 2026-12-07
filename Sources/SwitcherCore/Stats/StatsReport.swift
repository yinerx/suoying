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

/// 两个 App 之间来回切换的次数（不分方向）。
public struct PairCount: Equatable, Identifiable, Sendable {
    public let first: AppRef
    public let second: AppRef
    public let count: Int
    public var id: String { first.bundleID + "|" + second.bundleID }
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

    public static func == (lhs: StatsReport, rhs: StatsReport) -> Bool {
        lhs.period == rhs.period && lhs.appFilter == rhs.appFilter && lhs.total == rhs.total
            && lhs.apps == rhs.apps && lhs.buckets == rhs.buckets && lhs.previousTotal == rhs.previousTotal
            && lhs.heat == rhs.heat && lhs.triggers == rhs.triggers && lhs.confirms == rhs.confirms
            && lhs.pairs == rhs.pairs && lhs.sources == rhs.sources && lhs.destinations == rhs.destinations
    }
}

/// 把数据库里的行聚合成 `StatsReport`。纯函数。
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
        let calendar = period.calendar
        let cutoff = period.comparableCutoff(now: now)
        let comparablePrevious = previousRows.filter { row in
            guard let cutoff else { return true }
            if row.day < cutoff.dayKey { return true }
            return row.day == cutoff.dayKey && row.hour <= cutoff.hour
        }
        let grandTotal = rows.reduce(0) { $0 + $1.count }
        let selected = appFilter.map { id in rows.filter { $0.bundleID == id } } ?? rows
        let previousSelected = appFilter.map { id in comparablePrevious.filter { $0.bundleID == id } } ?? comparablePrevious

        func name(_ id: String) -> String { names[id].flatMap { $0.isEmpty ? nil : $0 } ?? id }

        // 排行
        var perApp: [String: Int] = [:]
        for row in rows { perApp[row.bundleID, default: 0] += row.count }
        var previousPerApp: [String: Int] = [:]
        for row in comparablePrevious { previousPerApp[row.bundleID, default: 0] += row.count }
        let apps = perApp.map { id, count in
            AppCount(
                bundleID: id, name: name(id), count: count,
                share: grandTotal > 0 ? Double(count) / Double(grandTotal) : 0,
                previousCount: previousPerApp[id] ?? 0
            )
        }
        .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }

        // 柱子
        let dayStarts = period.days
        var bucketTotals = Array(repeating: 0, count: period.bucketCount)
        var bucketApps = Array(repeating: [String: Int](), count: period.bucketCount)
        var hours = Array(repeating: 0, count: 24)
        var heat = Array(repeating: Array(repeating: 0, count: 24), count: 7)
        var triggers: [SwitchTrigger: Int] = [:]
        var confirms: [SwitchConfirm: Int] = [:]
        var sameApp = 0
        var weekdayCache: [Int: Int] = [:]
        for row in selected {
            if let index = period.bucket(day: row.day, hour: row.hour), index < bucketTotals.count {
                bucketTotals[index] += row.count
                bucketApps[index][row.bundleID, default: 0] += row.count
            }
            if (0..<24).contains(row.hour) {
                hours[row.hour] += row.count
                let weekday: Int
                if let cached = weekdayCache[row.day] {
                    weekday = cached
                } else {
                    let date = DayKey.date(row.day, calendar: calendar) ?? period.start
                    weekday = (calendar.component(.weekday, from: date) + 5) % 7
                    weekdayCache[row.day] = weekday
                }
                heat[weekday][row.hour] += row.count
            }
            triggers[row.trigger, default: 0] += row.count
            confirms[row.confirm, default: 0] += row.count
            if row.sameApp { sameApp += row.count }
        }
        let buckets: [StatsBucket] = (0..<period.bucketCount).map { index in
            let start: Date
            if period.kind == .day {
                start = calendar.date(byAdding: .hour, value: index, to: period.start) ?? period.start
            } else {
                start = dayStarts[index]
            }
            return StatsBucket(index: index, start: start, total: bucketTotals[index], perApp: bucketApps[index])
        }

        // 最常往返（不分方向，排除同应用）
        var pairTotals: [String: (String, String, Int)] = [:]
        var sourceTotals: [String: Int] = [:]
        var destinationTotals: [String: Int] = [:]
        for pair in pairs where pair.fromBundleID != pair.toBundleID {
            let a = min(pair.fromBundleID, pair.toBundleID)
            let b = max(pair.fromBundleID, pair.toBundleID)
            let key = a + "|" + b
            let current = pairTotals[key]?.2 ?? 0
            pairTotals[key] = (a, b, current + pair.count)
            if let appFilter {
                if pair.toBundleID == appFilter { sourceTotals[pair.fromBundleID, default: 0] += pair.count }
                if pair.fromBundleID == appFilter { destinationTotals[pair.toBundleID, default: 0] += pair.count }
            }
        }
        let pairCounts = pairTotals.values
            .filter { appFilter == nil || $0.0 == appFilter || $0.1 == appFilter }
            .map { PairCount(first: AppRef(bundleID: $0.0, name: name($0.0)), second: AppRef(bundleID: $0.1, name: name($0.1)), count: $0.2) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.id < $1.id }
        func ranked(_ totals: [String: Int]) -> [AppCount] {
            let sum = totals.values.reduce(0, +)
            return totals.map { AppCount(bundleID: $0.key, name: name($0.key), count: $0.value, share: sum > 0 ? Double($0.value) / Double(sum) : 0, previousCount: nil) }
                .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
        }

        return StatsReport(
            period: period,
            generatedAt: now,
            appFilter: appFilter,
            total: selected.reduce(0) { $0 + $1.count },
            sameAppCount: sameApp,
            elapsedDays: period.elapsedDays(now: now),
            previousTotal: previousSelected.reduce(0) { $0 + $1.count },
            previousIsPartial: cutoff != nil,
            apps: apps,
            buckets: buckets,
            hours: hours,
            heat: heat,
            triggers: triggers,
            confirms: confirms,
            pairs: Array(pairCounts.prefix(topPairs)),
            sources: Array(ranked(sourceTotals).prefix(3)),
            destinations: Array(ranked(destinationTotals).prefix(3)),
            grandTotal: grandTotal
        )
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
