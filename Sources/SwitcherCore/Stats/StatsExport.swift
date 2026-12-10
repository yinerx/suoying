import Foundation

/// 保持键顺序的 JSON 值，输出给 Agent 读，字段顺序与文档一致。
public indirect enum JSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double, places: Int)
    case string(String)
    case array([JSONValue])
    case object([(String, JSONValue)])

    public static func == (lhs: JSONValue, rhs: JSONValue) -> Bool {
        lhs.render(pretty: false) == rhs.render(pretty: false)
    }

    public func render(pretty: Bool, indent: Int = 0) -> String {
        switch self {
        case .null: return "null"
        case .bool(let value): return String(value)
        case .int(let value): return String(value)
        case .double(let value, let places): return Self.number(value, places: places)
        case .string(let value): return Self.quote(value)
        case .array(let items):
            let body = items.map { $0.render(pretty: pretty, indent: indent + 1) }
            return Self.container(body, open: "[", close: "]", pretty: pretty, indent: indent)
        case .object(let pairs):
            let colon = Self.colon(pretty: pretty)
            let body = pairs.map { Self.quote($0.0) + colon + $0.1.render(pretty: pretty, indent: indent + 1) }
            return Self.container(body, open: "{", close: "}", pretty: pretty, indent: indent)
        }
    }

    /// 小数按位数四舍五入，去掉末尾的 0；非有限值输出 null。
    private static func number(_ value: Double, places: Int) -> String {
        guard value.isFinite else { return "null" }
        let factor = pow(10.0, Double(places))
        let rounded = (value * factor).rounded() / factor
        var text = String(format: "%.\(places)f", rounded)
        while text.contains("."), text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        if text == "-0" { text = "0" }
        return text
    }

    private static func colon(pretty: Bool) -> String { pretty ? ": " : ":" }

    /// 数组与对象的外壳：`pretty` 时每项一行、按层级缩进两个空格；空的写成 `[]` / `{}`。
    private static func container(_ body: [String], open: String, close: String, pretty: Bool, indent: Int) -> String {
        if body.isEmpty { return open + close }
        guard pretty else { return open + body.joined(separator: ",") + close }
        let pad = String(repeating: "  ", count: indent + 1)
        let closePad = String(repeating: "  ", count: indent)
        return open + "\n" + body.map { pad + $0 }.joined(separator: ",\n") + "\n" + closePad + close
    }

    private static func quote(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }
}

/// 报告转 JSON / CSV。命令行输出与主窗口「导出」共用。
public enum StatsExport {
    public static let jsonSchemaVersion = 1

    public static func timestamp(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = timeZone
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    public static func dayString(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private static func appJSON(_ app: AppCount, compare: Bool) -> JSONValue {
        var fields: [(String, JSONValue)] = [
            ("bundle_id", .string(app.bundleID)),
            ("name", .string(app.name)),
            ("count", .int(app.count)),
            ("share", .double(app.share, places: 3)),
        ]
        if compare {
            fields.append(("previous_count", app.previousCount.map(JSONValue.int) ?? .null))
            fields.append(("change", app.change.map { .double($0, places: 3) } ?? .null))
        }
        return .object(fields)
    }

    /// `suoying stats` 的 JSON。`top` 为 nil 时列出全部 App。
    public static func json(
        _ report: StatsReport, top: Int?, compare: Bool, pausedRanges: [StatsStore.PauseRange]
    ) -> JSONValue {
        var fields = headFields(report)
        fields += appFields(report, top: top, compare: compare)
        fields += distributionFields(report)
        fields.append(("top_pairs", .array(report.pairs.map {
            .object([
                ("apps", .array([.string($0.first.bundleID), .string($0.second.bundleID)])),
                ("names", .array([.string($0.first.name), .string($0.second.name)])),
                ("count", .int($0.count)),
            ])
        })))
        fields.append(("paused_ranges", pausedJSON(pausedRanges, period: report.period)))
        return .object(fields)
    }

    /// 带统计页 ①、② 两项的 JSON：在 `json(_:top:compare:pausedRanges:)` 末尾追加
    /// `directed_pairs`（分方向的 App 对）与 `dwell`（每个 App 的停留时长）。
    public static func json(
        _ report: StatsReport, top: Int?, compare: Bool, pausedRanges: [StatsStore.PauseRange],
        pairGroups: [PairGroup], dwell: [AppDwell]
    ) -> JSONValue {
        guard case .object(var fields) = json(report, top: top, compare: compare, pausedRanges: pausedRanges) else {
            return .null
        }
        fields.append(("directed_pairs", .array(pairGroups.map(pairGroupJSON))))
        fields.append(("dwell", .array(dwell.map(dwellJSON))))
        return .object(fields)
    }

    static func pairGroupJSON(_ group: PairGroup) -> JSONValue {
        .object([("directions", .array(group.rows.map { row in
            .object([
                ("from", .string(row.from.bundleID)), ("from_name", .string(row.from.name)),
                ("to", .string(row.to.bundleID)), ("to_name", .string(row.to.name)),
                ("count", .int(row.count)),
            ])
        }))])
    }

    static func dwellJSON(_ app: AppDwell) -> JSONValue {
        .object([
            ("bundle_id", .string(app.bundleID)), ("name", .string(app.name)),
            ("seconds", .int(app.seconds)), ("visits", .int(app.visits)),
        ])
    }

    /// schema_version、generated_at、period、app（只看某个 App 时）、total、daily_average、same_app、previous。
    private static func headFields(_ report: StatsReport) -> [(String, JSONValue)] {
        let tz = report.period.calendar.timeZone
        let period = report.period
        var fields: [(String, JSONValue)] = [
            ("schema_version", .int(jsonSchemaVersion)),
            ("generated_at", .string(timestamp(report.generatedAt, timeZone: tz))),
            ("period", .object([
                ("type", .string(period.kind.rawValue)),
                ("start", .string(timestamp(period.start, timeZone: tz))),
                ("end", .string(timestamp(period.end, timeZone: tz))),
                ("timezone", .string(tz.identifier)),
            ])),
        ]
        if let app = report.appFilter {
            let name = report.apps.first { $0.bundleID == app }?.name ?? app
            fields.append(("app", .object([("bundle_id", .string(app)), ("name", .string(name))])))
        }
        fields.append(("total", .int(report.total)))
        fields.append(("daily_average", .double(report.dailyAverage, places: 1)))
        fields.append(("same_app", .int(report.sameAppCount)))
        let previous = period.previous
        fields.append(("previous", .object([
            ("total", .int(report.previousTotal)),
            ("change", report.change.map { .double($0, places: 3) } ?? .null),
            ("start", .string(timestamp(previous.start, timeZone: tz))),
            ("end", .string(timestamp(previous.end, timeZone: tz))),
            ("same_elapsed", .bool(report.previousIsPartial)),
        ])))
        return fields
    }

    /// 全部 App 时：top_apps、app_count；只看某个 App 时：share、from_apps、to_apps。
    private static func appFields(_ report: StatsReport, top: Int?, compare: Bool) -> [(String, JSONValue)] {
        guard report.appFilter != nil else {
            let apps = top.map { Array(report.apps.prefix($0)) } ?? report.apps
            return [
                ("top_apps", .array(apps.map { appJSON($0, compare: compare) })),
                ("app_count", .int(report.apps.count)),
            ]
        }
        let share = report.grandTotal > 0 ? Double(report.total) / Double(report.grandTotal) : 0
        return [
            ("share", .double(share, places: 3)),
            ("from_apps", .array(report.sources.map { appJSON($0, compare: false) })),
            ("to_apps", .array(report.destinations.map { appJSON($0, compare: false) })),
        ]
    }

    /// by_trigger、by_confirm、by_hour、by_day、busiest_day、peak_hour。
    private static func distributionFields(_ report: StatsReport) -> [(String, JSONValue)] {
        let calendar = report.period.calendar
        let isDay = report.period.kind == .day
        var fields: [(String, JSONValue)] = [
            ("by_trigger", .array(SwitchTrigger.allCases.map {
                shareJSON(key: $0.key, label: $0.label, count: report.triggers[$0] ?? 0, total: report.total)
            })),
            ("by_confirm", .array(SwitchConfirm.allCases.map {
                shareJSON(key: $0.key, label: $0.label, count: report.confirms[$0] ?? 0, total: report.total)
            })),
            ("by_hour", .array(report.hours.enumerated().map {
                .object([("hour", .int($0.offset)), ("count", .int($0.element))])
            })),
        ]
        if !isDay {
            fields.append(("by_day", .array(report.buckets.map {
                .object([("date", .string(dayString($0.start, calendar: calendar))), ("count", .int($0.total))])
            })))
        }
        if let busiest = report.busiestBucket, !isDay {
            fields.append(("busiest_day", .object([
                ("date", .string(dayString(busiest.start, calendar: calendar))), ("count", .int(busiest.total)),
            ])))
        }
        if let peak = report.peak {
            fields.append(("peak_hour", .object([
                ("weekday", .int(peak.weekday + 1)), ("hour", .int(peak.hour)), ("count", .int(peak.count)),
            ])))
        }
        return fields
    }

    private static func shareJSON(key: String, label: String, count: Int, total: Int) -> JSONValue {
        .object([
            ("key", .string(key)), ("label", .string(label)), ("count", .int(count)),
            ("share", .double(total > 0 ? Double(count) / Double(total) : 0, places: 3)),
        ])
    }

    /// 与这个周期有重叠的暂停时段。
    private static func pausedJSON(_ ranges: [StatsStore.PauseRange], period: StatsPeriod) -> JSONValue {
        let tz = period.calendar.timeZone
        let overlapping = ranges.filter { range in
            range.start < period.end && (range.end ?? .distantFuture) > period.start
        }
        return .array(overlapping.map {
            .object([
                ("start", .string(timestamp($0.start, timeZone: tz))),
                ("end", $0.end.map { .string(timestamp($0, timeZone: tz)) } ?? .null),
            ])
        })
    }

    // MARK: CSV

    /// UTF-8 BOM，Excel 打开中文不乱码。
    public static let bom = "\u{FEFF}"

    private static func csvField(_ text: String) -> String {
        if text.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return text
    }

    static func csvLine(_ fields: [String]) -> String {
        fields.map(csvField).joined(separator: ",") + "\r\n"
    }

    /// 明细：日期、小时、App、触发方式、确认方式、同应用、次数。
    public static func detailCSV(rows: [HourlyRow], names: [String: String], calendar: Calendar) -> String {
        var out = bom + csvLine(["日期", "小时", "App", "Bundle ID", "触发方式", "确认方式", "同应用", "次数"])
        let sorted = rows.sorted {
            ($0.day, $0.hour, $0.bundleID, $0.trigger.rawValue, $0.confirm.rawValue)
                < ($1.day, $1.hour, $1.bundleID, $1.trigger.rawValue, $1.confirm.rawValue)
        }
        for row in sorted {
            let date = DayKey.date(row.day, calendar: calendar).map { dayString($0, calendar: calendar) } ?? String(row.day)
            out += csvLine([
                date, String(format: "%02d:00", row.hour), names[row.bundleID] ?? row.bundleID, row.bundleID,
                row.trigger.label, row.confirm.label, row.sameApp ? "是" : "否", String(row.count),
            ])
        }
        return out
    }

    /// 停留时长明细：日期、小时、App、停留秒数、切入次数。秒数保留一位小数。
    public static func dwellCSV(rows: [DwellRow], names: [String: String], calendar: Calendar) -> String {
        var out = bom + csvLine(["日期", "小时", "App", "Bundle ID", "停留秒数", "切入次数"])
        let sorted = rows.sorted { ($0.day, $0.hour, $0.bundleID) < ($1.day, $1.hour, $1.bundleID) }
        for row in sorted {
            let date = DayKey.date(row.day, calendar: calendar).map { dayString($0, calendar: calendar) } ?? String(row.day)
            out += csvLine([
                date, String(format: "%02d:00", row.hour), names[row.bundleID] ?? row.bundleID, row.bundleID,
                String(format: "%.1f", Double(row.milliseconds) / 1000), String(row.visits),
            ])
        }
        return out
    }

    /// 汇总：App、次数、占比。
    public static func summaryCSV(_ report: StatsReport) -> String {
        var out = bom + csvLine(["App", "Bundle ID", "次数", "占比"])
        for app in report.apps {
            out += csvLine([app.name, app.bundleID, String(app.count), String(format: "%.1f%%", app.share * 100)])
        }
        return out
    }
}
