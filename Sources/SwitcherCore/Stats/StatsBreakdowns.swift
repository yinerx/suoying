import Foundation

// 统计页的三张卡：① 经常来回切换的 App（分方向）、② 每个 App 的停留时间、③ 单个 App 的一天切换。
// 原则：只列事实，不替用户分类，不给建议。

// MARK: - ① 分方向的 App 对

/// 一个方向的切换次数：from → to。
public struct DirectedPair: Equatable, Identifiable, Sendable {
    public let from: AppRef
    public let to: AppRef
    public let count: Int
    public var id: String { from.bundleID + ">" + to.bundleID }
}

/// 同一对 App 的两个方向。两行紧挨着显示，各自计数，不合计。
/// 同一个 App 内的窗口切换（a → a）单独成组，只有一行。
public struct PairGroup: Equatable, Identifiable, Sendable {
    /// 两个 App：两行，次数较多的方向在前，一样多时按 bundle id 排；某个方向没有切换时那一行是 0 次。
    /// 同一个 App 内：一行 a → a。
    public let rows: [DirectedPair]
    /// 同一个 App 内的窗口切换。
    public var isSameApp: Bool { rows.count == 1 && rows[0].from == rows[0].to }
    public var id: String { rows.map(\.from.bundleID).sorted().joined(separator: "|") }
    /// 组内次数较大的那个方向，用来给组排序。
    public var maxCount: Int { rows.map(\.count).max() ?? 0 }
    public var total: Int { rows.reduce(0) { $0 + $1.count } }
}

public enum PairGroupAggregator {
    private struct Key: Hashable {
        let from: String
        let to: String
    }

    /// 从 `pair_daily`（按方向、按天）汇总成 App 对。同一个 App 内的窗口切换（a → a）单独成组、只有一行。
    ///
    /// 组的排序：按组内次数较大的那个方向降序（a → a 组就是它的次数）；一样时按合计降序，再按 id，保证顺序稳定。
    /// 界面上不显示合计。
    public static func groups(pairs: [PairRow], names: [String: String], limit: Int? = nil) -> [PairGroup] {
        var totals: [Key: Int] = [:]
        for pair in pairs {
            totals[Key(from: pair.fromBundleID, to: pair.toBundleID), default: 0] += pair.count
        }
        var seen = Set<Key>()
        var groups: [PairGroup] = []
        for key in totals.keys {
            let a = min(key.from, key.to)
            let b = max(key.from, key.to)
            guard seen.insert(Key(from: a, to: b)).inserted else { continue }
            groups.append(group(a, b, totals: totals, names: names))
        }
        let sorted = groups.sorted(by: ranksBefore)
        return limit.map { Array(sorted.prefix($0)) } ?? sorted
    }

    private static func group(_ a: String, _ b: String, totals: [Key: Int], names: [String: String]) -> PairGroup {
        let forward = DirectedPair(from: ref(a, names), to: ref(b, names), count: totals[Key(from: a, to: b)] ?? 0)
        guard a != b else { return PairGroup(rows: [forward]) }
        let backward = DirectedPair(from: ref(b, names), to: ref(a, names), count: totals[Key(from: b, to: a)] ?? 0)
        return PairGroup(rows: backward.count > forward.count ? [backward, forward] : [forward, backward])
    }

    static func ranksBefore(_ lhs: PairGroup, _ rhs: PairGroup) -> Bool {
        if lhs.maxCount != rhs.maxCount { return lhs.maxCount > rhs.maxCount }
        if lhs.total != rhs.total { return lhs.total > rhs.total }
        return lhs.id < rhs.id
    }

    private static func ref(_ bundleID: String, _ names: [String: String]) -> AppRef {
        AppRef(bundleID: bundleID, name: StatsNames.display(bundleID, names))
    }
}

// MARK: - ② 停留时长

/// 一个 App 在一个周期里在前台的总时长与切入次数。
public struct AppDwell: Equatable, Identifiable, Sendable {
    public let bundleID: String
    public let name: String
    public let milliseconds: Int
    public let visits: Int
    public var id: String { bundleID }
    public var seconds: Int { Int((Double(milliseconds) / 1000).rounded()) }
}

public enum DwellAggregator {
    /// 每个 App 一行，按时长从长到短（一样长时按名称）。
    public static func rank(_ rows: [DwellRow], names: [String: String]) -> [AppDwell] {
        var milliseconds: [String: Int] = [:]
        var visits: [String: Int] = [:]
        for row in rows {
            milliseconds[row.bundleID, default: 0] += row.milliseconds
            visits[row.bundleID, default: 0] += row.visits
        }
        return milliseconds.map { id, value in
            AppDwell(bundleID: id, name: StatsNames.display(id, names), milliseconds: value, visits: visits[id] ?? 0)
        }
        .sorted { $0.milliseconds != $1.milliseconds ? $0.milliseconds > $1.milliseconds : $0.name < $1.name }
    }
}

/// 时长的中文写法：「17 小时 16 分」「22 分」「45 秒」「不到 1 秒」。分钟向下取整，不四舍五入成更长。
public enum DwellFormat {
    public static func text(milliseconds: Int) -> String {
        let seconds = milliseconds / 1000
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        if hours > 0 { return minutes > 0 ? "\(hours) 小时 \(minutes) 分" : "\(hours) 小时" }
        if minutes > 0 { return "\(minutes) 分" }
        return seconds > 0 ? "\(seconds) 秒" : "不到 1 秒"
    }
}

// MARK: - ③ 单个 App 的一天切换

/// 某一天切到某个 App 的次数，按小时 0 至 23 点。
///
/// 口径：所有切到它的次数，包括同一个 App 内的窗口切换（`same_app = 1`，a → a）。
public struct DaySwitches: Equatable, Sendable {
    public let dayKey: Int
    /// 当天被切到过的 App（含同一个 App 内的窗口切换），按次数从多到少。App 选择器的候选项。
    public let apps: [AppCount]
    /// 实际显示的 App：选中的 App 当天有记录就用它，否则用当天次数最多的；当天没有记录为 nil。
    public let bundleID: String?
    /// 24 个数，下标是小时。
    public let hours: [Int]

    public var total: Int { hours.reduce(0, +) }

    public static func make(rows: [HourlyRow], dayKey: Int, preferred: String?, names: [String: String]) -> DaySwitches {
        let dayRows = rows.filter { $0.day == dayKey }
        var perApp: [String: Int] = [:]
        for row in dayRows { perApp[row.bundleID, default: 0] += row.count }
        let sum = perApp.values.reduce(0, +)
        let apps = perApp.map { id, count in
            AppCount(bundleID: id, name: StatsNames.display(id, names), count: count,
                     share: sum > 0 ? Double(count) / Double(sum) : 0, previousCount: nil)
        }
        .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
        let chosen = apps.contains { $0.bundleID == preferred } ? preferred : apps.first?.bundleID
        var hours = Array(repeating: 0, count: 24)
        for row in dayRows where row.bundleID == chosen && (0..<24).contains(row.hour) {
            hours[row.hour] += row.count
        }
        return DaySwitches(dayKey: dayKey, apps: apps, bundleID: chosen, hours: hours)
    }
}

// MARK: - 查询

/// 统计页三张卡一次取齐（同一次读，数字彼此一致）。
public struct StatsBreakdowns: Equatable, Sendable {
    public let pairGroups: [PairGroup]
    public let dwell: [AppDwell]
    public let day: DaySwitches
}

extension StatsQuery {
    /// - Parameters:
    ///   - period: ①、② 跟随的周期。
    ///   - day: ③ 看的那一天（不跟随周期）。
    ///   - preferredApp: ③ 选中的 App。
    public static func breakdowns(
        store: StatsStore, period: StatsPeriod, day: Date, preferredApp: String?, pairLimit: Int? = nil
    ) throws -> StatsBreakdowns {
        let names = try store.appMeta().mapValues(\.name)
        let pairs = try store.pairRows(fromDay: period.firstDayKey, toDay: period.lastDayKey)
        let dwell = try store.dwellRows(fromDay: period.firstDayKey, toDay: period.lastDayKey)
        let dayKey = DayKey.make(day, calendar: period.calendar)
        let dayRows = try store.hourlyRows(fromDay: dayKey, toDay: dayKey)
        return StatsBreakdowns(
            pairGroups: PairGroupAggregator.groups(pairs: pairs, names: names, limit: pairLimit),
            dwell: DwellAggregator.rank(dwell, names: names),
            day: DaySwitches.make(rows: dayRows, dayKey: dayKey, preferred: preferredApp, names: names)
        )
    }

    /// 一个周期的分方向 App 对（命令行与导出用）。
    public static func pairGroups(store: StatsStore, period: StatsPeriod, limit: Int? = nil) throws -> [PairGroup] {
        let names = try store.appMeta().mapValues(\.name)
        let pairs = try store.pairRows(fromDay: period.firstDayKey, toDay: period.lastDayKey)
        return PairGroupAggregator.groups(pairs: pairs, names: names, limit: limit)
    }

    /// 一个周期每个 App 的停留时长（命令行与导出用）。
    public static func dwell(store: StatsStore, period: StatsPeriod) throws -> [AppDwell] {
        let names = try store.appMeta().mapValues(\.name)
        return DwellAggregator.rank(try store.dwellRows(fromDay: period.firstDayKey, toDay: period.lastDayKey), names: names)
    }
}

/// 显示名：数据库里有名字用名字，没有用 bundle id。
enum StatsNames {
    static func display(_ bundleID: String, _ names: [String: String]) -> String {
        names[bundleID].flatMap { $0.isEmpty ? nil : $0 } ?? bundleID
    }
}
