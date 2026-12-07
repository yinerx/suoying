import Foundation

/// 统计周期：天 / 周 / 月。周起始跟随 `calendar.firstWeekday`（App 与 CLI 都用周一起始的公历）。
public struct StatsPeriod: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable {
        case day, week, month
    }

    public let kind: Kind
    /// 含。
    public let start: Date
    /// 不含。
    public let end: Date
    public let calendar: Calendar

    public init(kind: Kind, containing date: Date, calendar: Calendar) {
        self.kind = kind
        self.calendar = calendar
        let component: Calendar.Component
        switch kind {
        case .day: component = .day
        case .week: component = .weekOfYear
        case .month: component = .month
        }
        let interval = calendar.dateInterval(of: component, for: date)
            ?? DateInterval(start: calendar.startOfDay(for: date), duration: 86_400)
        start = interval.start
        end = interval.end
    }

    /// 周一起始、本地时区的公历。App 与 CLI 用同一份，数字才对得上。
    public static func standardCalendar(timeZone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "zh_CN")
        return calendar
    }

    public var previous: StatsPeriod {
        StatsPeriod(kind: kind, containing: start.addingTimeInterval(-1), calendar: calendar)
    }

    public var next: StatsPeriod {
        StatsPeriod(kind: kind, containing: end.addingTimeInterval(1), calendar: calendar)
    }

    public func contains(_ date: Date) -> Bool { date >= start && date < end }

    /// 每一天的开始时间（天视图只有一个）。
    public var days: [Date] {
        var result: [Date] = []
        var cursor = start
        while cursor < end {
            result.append(cursor)
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = nextDay
        }
        return result
    }

    public var firstDayKey: Int { DayKey.make(start, calendar: calendar) }
    public var lastDayKey: Int { DayKey.make(end.addingTimeInterval(-1), calendar: calendar) }

    /// 到 `now` 为止已经过去（含今天）的天数，至少 1；整段都在过去时就是总天数。
    public func elapsedDays(now: Date) -> Int {
        if now >= end { return days.count }
        if now < start { return 0 }
        let today = calendar.startOfDay(for: now)
        return max(1, days.filter { $0 <= today }.count)
    }

    /// 当前周期没过完时，上一周期只取「同期」：和本期已过去的时长一样长。
    /// 截到上一周期里对应那一天的当前小时（含）。返回 nil 表示取上一周期全部。
    public func comparableCutoff(now: Date) -> (dayKey: Int, hour: Int)? {
        guard contains(now) else { return nil }
        let prev = previous
        switch kind {
        case .day:
            let hour = calendar.component(.hour, from: now)
            return (prev.firstDayKey, hour)
        case .week, .month:
            let elapsed = elapsedDays(now: now)
            let prevDays = prev.days
            guard elapsed - 1 < prevDays.count else { return nil }
            return (DayKey.make(prevDays[elapsed - 1], calendar: calendar), calendar.component(.hour, from: now))
        }
    }

    /// 天视图返回 0…23；周、月返回每天。
    public var bucketCount: Int { kind == .day ? 24 : days.count }

    /// 某一行落在第几个桶。
    public func bucket(day: Int, hour: Int) -> Int? {
        if kind == .day { return day == firstDayKey ? hour : nil }
        let keys = days.map { DayKey.make($0, calendar: calendar) }
        return keys.firstIndex(of: day)
    }

    /// 解析 `2026-12-07` 这样的日期。
    public static func parseDate(_ text: String, calendar: Calendar) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var c = DateComponents()
        c.year = parts[0]
        c.month = parts[1]
        c.day = parts[2]
        c.hour = 12
        guard let date = calendar.date(from: c) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == parts[0], check.month == parts[1], check.day == parts[2] else { return nil }
        return date
    }
}
