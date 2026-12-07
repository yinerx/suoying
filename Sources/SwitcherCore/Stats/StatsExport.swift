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
        let pad = pretty ? String(repeating: "  ", count: indent + 1) : ""
        let closePad = pretty ? String(repeating: "  ", count: indent) : ""
        let newline = pretty ? "\n" : ""
        let colon = pretty ? ": " : ":"
        switch self {
        case .null: return "null"
        case .bool(let value): return value ? "true" : "false"
        case .int(let value): return String(value)
        case .double(let value, let places):
            guard value.isFinite else { return "null" }
            let factor = pow(10.0, Double(places))
            let rounded = (value * factor).rounded() / factor
            var text = String(format: "%.\(places)f", rounded)
            while text.contains("."), text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
            if text == "-0" { text = "0" }
            return text
        case .string(let value): return Self.quote(value)
        case .array(let items):
            if items.isEmpty { return "[]" }
            let body = items.map { pad + $0.render(pretty: pretty, indent: indent + 1) }
            return "[" + newline + body.joined(separator: "," + newline) + newline + closePad + "]"
        case .object(let pairs):
            if pairs.isEmpty { return "{}" }
            let body = pairs.map { pad + Self.quote($0.0) + colon + $0.1.render(pretty: pretty, indent: indent + 1) }
            return "{" + newline + body.joined(separator: "," + newline) + newline + closePad + "}"
        }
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
        let calendar = report.period.calendar
        let tz = calendar.timeZone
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
        if report.appFilter == nil {
            let apps = top.map { Array(report.apps.prefix($0)) } ?? report.apps
            fields.append(("top_apps", .array(apps.map { appJSON($0, compare: compare) })))
            fields.append(("app_count", .int(report.apps.count)))
        } else {
            fields.append(("share", .double(report.grandTotal > 0 ? Double(report.total) / Double(report.grandTotal) : 0, places: 3)))
            fields.append(("from_apps", .array(report.sources.map { appJSON($0, compare: false) })))
            fields.append(("to_apps", .array(report.destinations.map { appJSON($0, compare: false) })))
        }
        fields.append(("by_trigger", .array(SwitchTrigger.allCases.map { trigger in
            let count = report.triggers[trigger] ?? 0
            return .object([
                ("key", .string(trigger.key)), ("label", .string(trigger.label)), ("count", .int(count)),
                ("share", .double(report.total > 0 ? Double(count) / Double(report.total) : 0, places: 3)),
            ])
        })))
        fields.append(("by_confirm", .array(SwitchConfirm.allCases.map { confirm in
            let count = report.confirms[confirm] ?? 0
            return .object([
                ("key", .string(confirm.key)), ("label", .string(confirm.label)), ("count", .int(count)),
                ("share", .double(report.total > 0 ? Double(count) / Double(report.total) : 0, places: 3)),
            ])
        })))
        fields.append(("by_hour", .array(report.hours.enumerated().map {
            .object([("hour", .int($0.offset)), ("count", .int($0.element))])
        })))
        if period.kind != .day {
            fields.append(("by_day", .array(report.buckets.map {
                .object([("date", .string(dayString($0.start, calendar: calendar))), ("count", .int($0.total))])
            })))
        }
        if let busiest = report.busiestBucket, period.kind != .day {
            fields.append(("busiest_day", .object([
                ("date", .string(dayString(busiest.start, calendar: calendar))), ("count", .int(busiest.total)),
            ])))
        }
        if let peak = report.peak {
            fields.append(("peak_hour", .object([
                ("weekday", .int(peak.weekday + 1)), ("hour", .int(peak.hour)), ("count", .int(peak.count)),
            ])))
        }
        fields.append(("top_pairs", .array(report.pairs.map {
            .object([
                ("apps", .array([.string($0.first.bundleID), .string($0.second.bundleID)])),
                ("names", .array([.string($0.first.name), .string($0.second.name)])),
                ("count", .int($0.count)),
            ])
        })))
        let overlapping = pausedRanges.filter { range in
            range.start < period.end && (range.end ?? .distantFuture) > period.start
        }
        fields.append(("paused_ranges", .array(overlapping.map {
            .object([
                ("start", .string(timestamp($0.start, timeZone: tz))),
                ("end", $0.end.map { .string(timestamp($0, timeZone: tz)) } ?? .null),
            ])
        })))
        return .object(fields)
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

    private static func csvLine(_ fields: [String]) -> String {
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

    /// 汇总：App、次数、占比。
    public static func summaryCSV(_ report: StatsReport) -> String {
        var out = bom + csvLine(["App", "Bundle ID", "次数", "占比"])
        for app in report.apps {
            out += csvLine([app.name, app.bundleID, String(app.count), String(format: "%.1f%%", app.share * 100)])
        }
        return out
    }
}
