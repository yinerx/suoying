import Foundation

/// 切换统计的纯数据模型：只依赖 Foundation，App 与命令行工具 `suoying` 共用。
///
/// 口径：一次切换 = 前台 App 从 A 变成 B（任何方式：梭影、系统 ⌘Tab、Dock、点击窗口、Spotlight、
/// Raycast 之类的快捷键等），由 `SwitchDetector` 判定；经梭影完成的切换带上梭影的触发与确认方式，其余记为「其他方式」。
/// 同一个 App 内的窗口切换也是一次切换，记为 a → a（same_app = 1，同时进 pair_daily）：经梭影的按提交记，
/// 不经梭影的由 `WindowSwitchDetector` 按 AX 焦点窗口变化判定，两者不重复。
/// 旧版本只记经梭影的切换，旧数据不迁移，与新数据并存（见 docs/cli-schema.md）。

/// 会话是怎么开始的。数值写进数据库，只能新增，不能改。
public enum SwitchTrigger: Int, CaseIterable, Codable, Sendable {
    case commandTab = 0
    case commandShiftTab = 1
    case commandBacktick = 2
    /// 不经梭影的切换（系统 ⌘Tab、Dock、点击窗口、快捷键启动器等）。
    case other = 3

    public var label: String {
        switch self {
        case .commandTab: return "⌘Tab"
        case .commandShiftTab: return "⌘⇧Tab"
        case .commandBacktick: return "⌘`"
        case .other: return "其他方式"
        }
    }

    /// JSON 里用的稳定名字。
    public var key: String {
        switch self {
        case .commandTab: return "cmd_tab"
        case .commandShiftTab: return "cmd_shift_tab"
        case .commandBacktick: return "cmd_backtick"
        case .other: return "other"
        }
    }
}

/// 会话是怎么确认的。数值写进数据库，只能新增，不能改。
public enum SwitchConfirm: Int, CaseIterable, Codable, Sendable {
    case releaseModifier = 0
    case enterKey = 1
    case mouseClick = 2
    /// 不经梭影的切换，没有确认方式。
    case other = 3

    public var label: String {
        switch self {
        case .releaseModifier: return "松开 ⌘"
        case .enterKey: return "回车确认"
        case .mouseClick: return "鼠标点击"
        case .other: return "其他方式"
        }
    }

    public var key: String {
        switch self {
        case .releaseModifier: return "release"
        case .enterKey: return "enter"
        case .mouseClick: return "mouse"
        case .other: return "other"
        }
    }
}

/// 一个 App 的身份：bundle id 为主键，显示名只用于展示。
public struct AppRef: Hashable, Codable, Sendable {
    public let bundleID: String
    public let name: String

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}

/// 一次要记下来的切换。只在内存里短暂存在，落盘时已聚合到小时。
public struct SwitchRecord: Equatable, Sendable {
    public let date: Date
    public let target: AppRef
    public let source: AppRef?
    public let trigger: SwitchTrigger
    public let confirm: SwitchConfirm

    public init(date: Date, target: AppRef, source: AppRef?, trigger: SwitchTrigger, confirm: SwitchConfirm) {
        self.date = date
        self.target = target
        self.source = source
        self.trigger = trigger
        self.confirm = confirm
    }

    /// 来源与目标是同一个 App（a → a）：同一个 App 内的窗口切换，经梭影（⌘`、⌘Tab 选同 App 的另一扇窗口）或不经梭影
    /// （系统 ⌘`、点击同一 App 的另一扇窗口，见 `WindowSwitchDetector`）。
    public var isSameApp: Bool { source?.bundleID == target.bundleID }
}

/// 决定一次提交算不算切换。纯函数，便于单测。
public enum SwitchCountingPolicy {
    /// - Parameters:
    ///   - chosenIsFrontWindow: 选中的就是会话开始时最前面那扇窗口（切了等于没切）。
    ///   - paused: 用户暂停了记录。
    ///   - excluded: 被排除的 bundle id。
    public static func shouldCount(
        _ record: SwitchRecord, chosenIsFrontWindow: Bool, paused: Bool, excluded: Set<String>
    ) -> Bool {
        if paused || chosenIsFrontWindow { return false }
        if excluded.contains(record.target.bundleID) { return false }
        if let source = record.source, excluded.contains(source.bundleID) { return false }
        return true
    }
}

/// `hourly` 表里的一行。
public struct HourlyRow: Equatable, Sendable {
    public let day: Int
    public let hour: Int
    public let bundleID: String
    public let trigger: SwitchTrigger
    public let confirm: SwitchConfirm
    public let sameApp: Bool
    public let count: Int

    public init(day: Int, hour: Int, bundleID: String, trigger: SwitchTrigger, confirm: SwitchConfirm, sameApp: Bool, count: Int) {
        self.day = day
        self.hour = hour
        self.bundleID = bundleID
        self.trigger = trigger
        self.confirm = confirm
        self.sameApp = sameApp
        self.count = count
    }
}

/// `pair_daily` 表里的一行。
public struct PairRow: Equatable, Sendable {
    public let day: Int
    public let fromBundleID: String
    public let toBundleID: String
    public let count: Int

    public init(day: Int, fromBundleID: String, toBundleID: String, count: Int) {
        self.day = day
        self.fromBundleID = fromBundleID
        self.toBundleID = toBundleID
        self.count = count
    }
}

/// `dwell_hourly` 表里的一行：某个 App 在某一小时里在前台的总时长与切入次数。
public struct DwellRow: Equatable, Sendable {
    public let day: Int
    public let hour: Int
    public let bundleID: String
    public let milliseconds: Int
    /// 前台 App 变成它的次数（记在这次切入开始的那个小时）。
    public let visits: Int

    public init(day: Int, hour: Int, bundleID: String, milliseconds: Int, visits: Int) {
        self.day = day
        self.hour = hour
        self.bundleID = bundleID
        self.milliseconds = milliseconds
        self.visits = visits
    }
}

/// 把一批切换与停留聚合成要 upsert 的增量。App 在内存里攒，定时落盘。
public struct StatsBatch: Equatable, Sendable {
    public struct HourKey: Hashable, Sendable {
        public let day: Int
        public let hour: Int
        public let bundleID: String
        public let trigger: SwitchTrigger
        public let confirm: SwitchConfirm
        public let sameApp: Bool
    }

    public struct PairKey: Hashable, Sendable {
        public let day: Int
        public let from: String
        public let to: String
    }

    public struct DwellKey: Hashable, Sendable {
        public let day: Int
        public let hour: Int
        public let bundleID: String
    }

    public struct DwellValue: Equatable, Sendable {
        public var milliseconds = 0
        public var visits = 0
    }

    public private(set) var hourly: [HourKey: Int] = [:]
    public private(set) var pairs: [PairKey: Int] = [:]
    public private(set) var apps: [String: (name: String, lastSeen: Date)] = [:]
    public private(set) var dwell: [DwellKey: DwellValue] = [:]
    /// 停留时长里出现的 App 显示名。只补名字，不改 `app_meta.last_seen`（那是「最后一次被切到」）。
    public private(set) var dwellNames: [String: String] = [:]

    public init() {}

    public var isEmpty: Bool { hourly.isEmpty && dwell.isEmpty }
    public var totalCount: Int { hourly.values.reduce(0, +) }

    public mutating func add(_ record: SwitchRecord, calendar: Calendar) {
        let day = DayKey.make(record.date, calendar: calendar)
        let hour = calendar.component(.hour, from: record.date)
        let key = HourKey(
            day: day, hour: hour, bundleID: record.target.bundleID,
            trigger: record.trigger, confirm: record.confirm, sameApp: record.isSameApp
        )
        hourly[key, default: 0] += 1
        apps[record.target.bundleID] = (record.target.name, record.date)
        if let source = record.source {
            pairs[PairKey(day: day, from: source.bundleID, to: record.target.bundleID), default: 0] += 1
            if apps[source.bundleID] == nil { apps[source.bundleID] = (source.name, record.date) }
        }
    }

    /// 一段前台停留：按小时切开累加；是切入时，切入次数记在开始的那个小时。
    public mutating func add(_ segment: DwellSegment, calendar: Calendar) {
        let slices = DwellSlicer.slices(from: segment.start, to: segment.end, calendar: calendar)
        for (index, slice) in slices.enumerated() {
            let key = DwellKey(day: slice.day, hour: slice.hour, bundleID: segment.app.bundleID)
            var value = dwell[key, default: DwellValue()]
            value.milliseconds += slice.milliseconds
            if index == 0, segment.isVisit { value.visits += 1 }
            dwell[key] = value
        }
        if !slices.isEmpty { dwellNames[segment.app.bundleID] = segment.app.name }
    }

    public static func == (lhs: StatsBatch, rhs: StatsBatch) -> Bool {
        lhs.hourly == rhs.hourly && lhs.pairs == rhs.pairs && Set(lhs.apps.keys) == Set(rhs.apps.keys)
            && lhs.dwell == rhs.dwell
    }
}

/// 本地日期键 yyyymmdd。
public enum DayKey {
    public static func make(_ date: Date, calendar: Calendar) -> Int {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return (c.year ?? 0) * 10000 + (c.month ?? 0) * 100 + (c.day ?? 0)
    }

    public static func date(_ key: Int, calendar: Calendar) -> Date? {
        var c = DateComponents()
        c.year = key / 10000
        c.month = (key / 100) % 100
        c.day = key % 100
        return calendar.date(from: c)
    }
}
