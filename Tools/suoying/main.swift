import AppKit
import Foundation

// suoying：梭影切换统计的只读命令行工具（随 App 分发在 Contents/Helpers/suoying）。
// 只读打开 ~/Library/Application Support/Suoying/stats.sqlite，与主窗口共用 SwitcherCore 的周期、聚合与导出代码。
// 完全非交互：不读标准输入、不弹提示、不写数据库。

enum ExitCode: Int32 {
    case ok = 0
    case failure = 1
    case usage = 2
    case database = 3
    case appNotFound = 4
}

struct CLIError: Error {
    let exit: ExitCode
    let code: String
    let message: String
}

// MARK: - 参数

struct Options {
    var command: [String] = []
    var flags: [String: String] = [:]
    var switches: Set<String> = []

    static let valueFlags: Set<String> = ["--period", "--date", "--app", "--top", "--by", "--format", "--output", "--kind"]
    static let switchFlags: Set<String> = ["--json", "--no-color", "--compare", "--help", "-h", "--version", "--all"]

    init(_ args: [String]) throws {
        var index = 0
        while index < args.count {
            let arg = args[index]
            if arg.hasPrefix("-") {
                var name = arg
                var inlineValue: String?
                if let eq = arg.firstIndex(of: "="), arg.hasPrefix("--") {
                    name = String(arg[..<eq])
                    inlineValue = String(arg[arg.index(after: eq)...])
                }
                if Self.valueFlags.contains(name) {
                    if let inlineValue {
                        flags[name] = inlineValue
                    } else {
                        guard index + 1 < args.count else {
                            throw CLIError(exit: .usage, code: "invalid_argument", message: "\(name) 需要一个值")
                        }
                        index += 1
                        flags[name] = args[index]
                    }
                } else if Self.switchFlags.contains(name) {
                    switches.insert(name == "-h" ? "--help" : name)
                } else {
                    throw CLIError(exit: .usage, code: "invalid_argument", message: "未知参数：\(arg)")
                }
            } else {
                command.append(arg)
            }
            index += 1
        }
    }

    func has(_ name: String) -> Bool { switches.contains(name) }
    func value(_ name: String) -> String? { flags[name] }
}

// MARK: - 输出

let stdoutIsTTY = isatty(STDOUT_FILENO) != 0
var jsonMode = !stdoutIsTTY
var useColor = stdoutIsTTY && ProcessInfo.processInfo.environment["NO_COLOR"] == nil

func writeOut(_ text: String) {
    FileHandle.standardOutput.write((text.hasSuffix("\n") ? text : text + "\n").data(using: .utf8)!)
}

func writeErr(_ text: String) {
    FileHandle.standardError.write((text + "\n").data(using: .utf8)!)
}

func fail(_ error: CLIError) -> Never {
    if jsonMode {
        let json = JSONValue.object([("error", .object([("code", .string(error.code)), ("message", .string(error.message))]))])
        writeErr(json.render(pretty: false))
    } else {
        writeErr("suoying: \(error.message)")
    }
    exit(error.exit.rawValue)
}

func style(_ text: String, _ code: String) -> String {
    useColor ? "\u{1B}[\(code)m\(text)\u{1B}[0m" : text
}

func bold(_ text: String) -> String { style(text, "1") }
func dim(_ text: String) -> String { style(text, "2") }

/// 终端显示宽度：中日韩字符与全角符号算 2 列。
func displayWidth(_ text: String) -> Int {
    text.unicodeScalars.reduce(0) { width, scalar in
        let v = scalar.value
        if v == 0x200B || (0x0300...0x036F).contains(v) || v == 0xFE0F { return width }
        let wide = (0x1100...0x115F).contains(v) || (0x2E80...0xA4CF).contains(v) || (0xAC00...0xD7A3).contains(v)
            || (0xF900...0xFAFF).contains(v) || (0xFE30...0xFE4F).contains(v) || (0xFF00...0xFF60).contains(v)
            || (0xFFE0...0xFFE6).contains(v) || (0x1F300...0x1FAFF).contains(v) || (0x20000...0x3FFFD).contains(v)
        return width + (wide ? 2 : 1)
    }
}

func pad(_ text: String, _ width: Int, right: Bool = false) -> String {
    let fill = String(repeating: " ", count: max(0, width - displayWidth(text)))
    return right ? fill + text : text + fill
}

func truncate(_ text: String, _ width: Int) -> String {
    guard displayWidth(text) > width else { return text }
    var out = ""
    for ch in text {
        if displayWidth(out + String(ch)) > width - 1 { break }
        out.append(ch)
    }
    return out + "…"
}

/// 对齐的表格。`rightAligned` 标出右对齐的列。
func table(_ header: [String], _ rows: [[String]], rightAligned: Set<Int>) -> String {
    var widths = header.map(displayWidth)
    for row in rows {
        for (i, cell) in row.enumerated() { widths[i] = max(widths[i], displayWidth(cell)) }
    }
    func line(_ cells: [String]) -> String {
        cells.enumerated().map { pad($1, widths[$0], right: rightAligned.contains($0)) }.joined(separator: "  ")
    }
    var out = [dim(line(header))]
    out += rows.map(line)
    return out.joined(separator: "\n")
}

func formatCount(_ value: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.groupingSeparator = ","
    return formatter.string(from: NSNumber(value: value)) ?? String(value)
}

func percent(_ value: Double) -> String { String(format: "%.1f%%", value * 100) }

func changeText(_ change: Double?) -> String {
    guard let change else { return "–" }
    let text = String(format: "%@%.1f%%", change >= 0 ? "+" : "−", abs(change) * 100)
    return style(text, change >= 0 ? "32" : "31")
}

// MARK: - 文案

enum Formatters {
    static let weekdayNames = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

    static func weekday(_ date: Date, calendar: Calendar) -> String {
        weekdayNames[(calendar.component(.weekday, from: date) + 5) % 7]
    }

    static func previousName(_ kind: StatsPeriod.Kind) -> String {
        switch kind {
        case .day: return "昨天"
        case .week: return "上周"
        case .month: return "上月"
        }
    }
}

// MARK: - 环境

let calendar = StatsPeriod.standardCalendar()
let now = Date()
let appBundleID = "io.github.yinerx.suoying"

/// helper 在 梭影.app/Contents/Helpers/suoying，往上两级就是 Contents/Info.plist。
func enclosingAppInfo() -> (version: String?, build: String?, appPath: String?) {
    let exe = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    let resolved = (Bundle.main.executableURL ?? exe).resolvingSymlinksInPath()
    let contents = resolved.deletingLastPathComponent().deletingLastPathComponent()
    let plist = contents.appendingPathComponent("Info.plist")
    return appInfo(contents: contents)
}

/// 读 `<App>.app/Contents/Info.plist` 的版本号与 App 路径。
func appInfo(contents: URL) -> (version: String?, build: String?, appPath: String?) {
    let plist = contents.appendingPathComponent("Info.plist")
    guard let info = NSDictionary(contentsOf: plist) as? [String: Any] else { return (nil, nil, nil) }
    return (info["CFBundleShortVersionString"] as? String, info["CFBundleVersion"] as? String,
            contents.deletingLastPathComponent().path)
}

func openStore() -> StatsStore {
    let url = StatsStore.defaultURL
    guard FileManager.default.fileExists(atPath: url.path) else {
        fail(CLIError(exit: .database, code: "database_not_found",
                      message: "还没有统计数据库（\(url.path)）。打开梭影并通过 ⌘Tab 切换几次后再试。"))
    }
    do {
        return try StatsStore(url: url, mode: .readOnly)
    } catch {
        fail(CLIError(exit: .database, code: "database_unreadable", message: String(describing: error)))
    }
}

func parsePeriod(_ options: Options, allowAll: Bool = false) -> StatsPeriod? {
    let raw = options.value("--period") ?? "week"
    if allowAll, raw == "all" { return nil }
    guard let kind = StatsPeriod.Kind(rawValue: raw) else {
        fail(CLIError(exit: .usage, code: "invalid_argument", message: "--period 只能是 day、week 或 month\(allowAll ? "、all" : "")，收到：\(raw)"))
    }
    var anchor = now
    if let text = options.value("--date") {
        guard let date = StatsPeriod.parseDate(text, calendar: calendar) else {
            fail(CLIError(exit: .usage, code: "invalid_argument", message: "--date 需要 YYYY-MM-DD 格式，收到：\(text)"))
        }
        anchor = date
    }
    return StatsPeriod(kind: kind, containing: anchor, calendar: calendar)
}

func parseTop(_ options: Options, default value: Int?) -> Int? {
    guard let text = options.value("--top") else { return value }
    guard let top = Int(text), top > 0 else {
        fail(CLIError(exit: .usage, code: "invalid_argument", message: "--top 需要正整数，收到：\(text)"))
    }
    return top
}

func periodLabel(_ period: StatsPeriod) -> String {
    let start = StatsExport.dayString(period.start, calendar: calendar)
    let last = StatsExport.dayString(period.end.addingTimeInterval(-1), calendar: calendar)
    let name: String
    switch period.kind {
    case .day: name = "天"
    case .week: name = "周"
    case .month: name = "月"
    }
    return period.kind == .day ? "\(start)（\(name)）" : "\(start) 至 \(last)（\(name)）"
}

// MARK: - 子命令

func runStats(_ options: Options) {
    if options.command.count > 1 {
        if options.command[1] == "export" { return runExport(options) }
        fail(CLIError(exit: .usage, code: "invalid_argument", message: "未知子命令：stats \(options.command[1])"))
    }
    let period = parsePeriod(options)!
    let by = options.value("--by") ?? "app"
    guard ["app", "trigger", "confirm", "hour", "day"].contains(by) else {
        fail(CLIError(exit: .usage, code: "invalid_argument", message: "--by 只能是 app、trigger、confirm、hour、day，收到：\(by)"))
    }
    let top = parseTop(options, default: 10)
    let store = openStore()
    let app = options.value("--app")
    let report: StatsReport
    do {
        report = try StatsQuery.report(store: store, period: period, now: now, appFilter: app)
    } catch {
        fail(CLIError(exit: .database, code: "database_unreadable", message: String(describing: error)))
    }
    if let app, report.total == 0, !report.apps.contains(where: { $0.bundleID == app }) {
        let known = (try? store.appMeta()[app]) ?? nil
        if known == nil {
            fail(CLIError(exit: .appNotFound, code: "app_not_found", message: "这个周期里没有 \(app) 的记录（bundle id 区分大小写，可用 suoying apps 查看）"))
        }
    }
    let pauses = (try? store.pauseRanges()) ?? []
    if jsonMode {
        writeOut(StatsExport.json(report, top: top, compare: options.has("--compare"), pausedRanges: pauses).render(pretty: true))
        return
    }
    printStatsTable(report, by: by, top: top, compare: options.has("--compare"), pauses: pauses)
}

func printStatsTable(_ report: StatsReport, by: String, top: Int?, compare: Bool, pauses: [StatsStore.PauseRange]) {
    var lines: [String] = []
    let title = report.appFilter.map { id in "\(report.apps.first { $0.bundleID == id }?.name ?? id) 的切换统计" } ?? "梭影切换统计"
    lines.append(bold(title) + "  " + dim(periodLabel(report.period)))
    let previous = Formatters.previousName(report.period.kind) + (report.previousIsPartial ? "同期" : "")
    lines.append("总切换 \(bold(formatCount(report.total))) 次 · 日均 \(String(format: "%.1f", report.dailyAverage)) · 较\(previous) \(changeText(report.change))（\(formatCount(report.previousTotal)) 次）· 同应用切窗 \(formatCount(report.sameAppCount)) 次")
    if pauses.contains(where: { $0.end == nil }) {
        lines.append(style("⏸ 统计当前已暂停", "33"))
    }
    lines.append("")
    switch by {
    case "trigger":
        lines.append(table(["触发方式", "次数", "占比"], SwitchTrigger.allCases.map { t in
            let count = report.triggers[t] ?? 0
            return [t.label, formatCount(count), percent(report.total > 0 ? Double(count) / Double(report.total) : 0)]
        }, rightAligned: [1, 2]))
    case "confirm":
        lines.append(table(["确认方式", "次数", "占比"], SwitchConfirm.allCases.map { c in
            let count = report.confirms[c] ?? 0
            return [c.label, formatCount(count), percent(report.total > 0 ? Double(count) / Double(report.total) : 0)]
        }, rightAligned: [1, 2]))
    case "hour":
        let maxValue = max(report.hours.max() ?? 0, 1)
        lines.append(table(["时段", "次数", ""], report.hours.enumerated().map { hour, count in
            [String(format: "%02d:00", hour), formatCount(count), String(repeating: "▇", count: Int((Double(count) / Double(maxValue) * 30).rounded()))]
        }, rightAligned: [1]))
    case "day":
        let maxValue = max(report.buckets.map(\.total).max() ?? 0, 1)
        let rows: [[String]]
        if report.period.kind == .day {
            rows = [[StatsExport.dayString(report.period.start, calendar: calendar), formatCount(report.total), ""]]
        } else {
            rows = report.buckets.map { bucket in
                ["\(StatsExport.dayString(bucket.start, calendar: calendar)) \(Formatters.weekday(bucket.start, calendar: calendar))",
                 formatCount(bucket.total), String(repeating: "▇", count: Int((Double(bucket.total) / Double(maxValue) * 30).rounded()))]
            }
        }
        lines.append(table(["日期", "次数", ""], rows, rightAligned: [1]))
    default:
        if report.appFilter != nil {
            lines.append(table(["从哪里切来", "次数", "占比"], report.sources.map { [truncate($0.name, 28), formatCount($0.count), percent($0.share)] }, rightAligned: [1, 2]))
            lines.append("")
            lines.append(table(["切走之后去哪", "次数", "占比"], report.destinations.map { [truncate($0.name, 28), formatCount($0.count), percent($0.share)] }, rightAligned: [1, 2]))
        } else {
            let apps = top.map { Array(report.apps.prefix($0)) } ?? report.apps
            var header = ["#", "App", "Bundle ID", "次数", "占比"]
            if compare { header += ["上期", "涨跌"] }
            let rows: [[String]] = apps.enumerated().map { index, app in
                var row = [String(index + 1), truncate(app.name, 24), truncate(app.bundleID, 34), formatCount(app.count), percent(app.share)]
                if compare { row += [app.previousCount.map(formatCount) ?? "–", changeText(app.change)] }
                return row
            }
            if rows.isEmpty {
                lines.append(dim("这个周期还没有通过梭影的切换。"))
            } else {
                lines.append(table(header, rows, rightAligned: compare ? [0, 3, 4, 5, 6] : [0, 3, 4]))
                if report.apps.count > apps.count {
                    let rest = report.apps.dropFirst(apps.count)
                    lines.append(dim("其他 \(rest.count) 个 App，共 \(formatCount(rest.reduce(0) { $0 + $1.count })) 次"))
                }
            }
            if let pair = report.pairs.first {
                lines.append("")
                lines.append("最常往返：\(pair.first.name) ⇄ \(pair.second.name)，共 \(formatCount(pair.count)) 次")
            }
            if let peak = report.peak {
                lines.append("最忙时段：\(Formatters.weekdayNames[peak.weekday]) \(peak.hour):00 至 \(peak.hour + 1):00（\(formatCount(peak.count)) 次）")
            }
        }
    }
    writeOut(lines.joined(separator: "\n"))
}

func runExport(_ options: Options) {
    let format = options.value("--format") ?? "csv"
    guard ["csv", "json"].contains(format) else {
        fail(CLIError(exit: .usage, code: "invalid_argument", message: "--format 只能是 csv 或 json，收到：\(format)"))
    }
    let kind = options.value("--kind") ?? "detail"
    guard ["detail", "summary"].contains(kind) else {
        fail(CLIError(exit: .usage, code: "invalid_argument", message: "--kind 只能是 detail 或 summary，收到：\(kind)"))
    }
    let period = parsePeriod(options)!
    let store = openStore()
    let app = options.value("--app")
    let text: String
    do {
        if format == "json" {
            let report = try StatsQuery.report(store: store, period: period, now: now, appFilter: app)
            text = StatsExport.json(report, top: nil, compare: true, pausedRanges: try store.pauseRanges()).render(pretty: true) + "\n"
        } else if kind == "summary" {
            text = StatsExport.summaryCSV(try StatsQuery.report(store: store, period: period, now: now))
        } else {
            var rows = try store.hourlyRows(fromDay: period.firstDayKey, toDay: period.lastDayKey)
            if let app { rows = rows.filter { $0.bundleID == app } }
            text = StatsExport.detailCSV(rows: rows, names: try store.appMeta().mapValues(\.name), calendar: calendar)
        }
    } catch {
        fail(CLIError(exit: .database, code: "database_unreadable", message: String(describing: error)))
    }
    if let output = options.value("--output") {
        let url = URL(fileURLWithPath: (output as NSString).expandingTildeInPath)
        do {
            try text.data(using: .utf8)!.write(to: url, options: .atomic)
        } catch {
            fail(CLIError(exit: .failure, code: "write_failed", message: "无法写入 \(url.path)：\(error.localizedDescription)"))
        }
        if jsonMode {
            writeOut(JSONValue.object([("schema_version", .int(StatsExport.jsonSchemaVersion)), ("output", .string(url.path)), ("bytes", .int(text.utf8.count))]).render(pretty: false))
        } else {
            writeOut("已导出到 \(url.path)")
        }
    } else {
        FileHandle.standardOutput.write(text.data(using: .utf8)!)
    }
}

func runApps(_ options: Options) {
    let period = parsePeriod(options, allowAll: true)
    let store = openStore()
    let apps: [AppCount]
    let meta: [String: StatsStore.AppMeta]
    do {
        meta = try store.appMeta()
        if let period {
            apps = try StatsQuery.report(store: store, period: period, now: now).apps
        } else {
            let rows = try store.hourlyRows(fromDay: 0, toDay: 99_999_999)
            var totals: [String: Int] = [:]
            for row in rows { totals[row.bundleID, default: 0] += row.count }
            let sum = max(totals.values.reduce(0, +), 1)
            apps = totals.map { AppCount(bundleID: $0.key, name: meta[$0.key]?.name ?? $0.key, count: $0.value, share: Double($0.value) / Double(sum), previousCount: nil) }
                .sorted { $0.count > $1.count }
        }
    } catch {
        fail(CLIError(exit: .database, code: "database_unreadable", message: String(describing: error)))
    }
    if jsonMode {
        var fields: [(String, JSONValue)] = [
            ("schema_version", .int(StatsExport.jsonSchemaVersion)),
            ("generated_at", .string(StatsExport.timestamp(now, timeZone: calendar.timeZone))),
        ]
        if let period {
            fields.append(("period", .object([
                ("type", .string(period.kind.rawValue)),
                ("start", .string(StatsExport.timestamp(period.start, timeZone: calendar.timeZone))),
                ("end", .string(StatsExport.timestamp(period.end, timeZone: calendar.timeZone))),
                ("timezone", .string(calendar.timeZone.identifier)),
            ])))
        } else {
            fields.append(("period", .object([("type", .string("all"))])))
        }
        fields.append(("apps", .array(apps.map { app in
            .object([
                ("bundle_id", .string(app.bundleID)), ("name", .string(app.name)), ("count", .int(app.count)),
                ("share", .double(app.share, places: 3)),
                ("last_seen", meta[app.bundleID].map { .string(StatsExport.timestamp($0.lastSeen, timeZone: calendar.timeZone)) } ?? .null),
            ])
        })))
        writeOut(JSONValue.object(fields).render(pretty: true))
        return
    }
    writeOut(bold("出现过的 App") + "  " + dim(period.map(periodLabel) ?? "全部记录"))
    if apps.isEmpty {
        writeOut(dim("没有记录。"))
        return
    }
    writeOut(table(["App", "Bundle ID", "次数", "占比"], apps.map {
        [truncate($0.name, 24), $0.bundleID, formatCount($0.count), percent($0.share)]
    }, rightAligned: [2, 3]))
}

func runStatus(_ options: Options) {
    let url = StatsStore.defaultURL
    let exists = FileManager.default.fileExists(atPath: url.path)
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: appBundleID).first
    // 梭影在运行时报告正在运行的那一份（可能与命令行工具所在的 App 不是同一个版本），否则报告命令行工具所在的 App。
    let info = running?.bundleURL.map { appInfo(contents: $0.appendingPathComponent("Contents")) } ?? enclosingAppInfo()
    var paused = false
    var pausedSince: Date?
    var range: (first: Int, last: Int)?
    var total = 0
    var schema: Int?
    var size: Int64 = 0
    if exists, let store = try? StatsStore(url: url, mode: .readOnly) {
        paused = ((try? store.setting("paused")) ?? nil) == "1"
        pausedSince = ((try? store.pauseRanges()) ?? []).last { $0.end == nil }?.start
        range = (try? store.dayRange()) ?? nil
        total = (try? store.totalCount()) ?? 0
        schema = ((try? store.setting("schema_version")) ?? nil).flatMap(Int.init)
        for suffix in ["", "-wal"] {
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path + suffix)
            size += (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        }
    }
    let defaults = UserDefaults(suiteName: appBundleID)
    let excluded = defaults?.stringArray(forKey: "statsExcludedBundles") ?? []
    let retention = defaults?.integer(forKey: "statsRetentionMonths") ?? 0
    func day(_ key: Int) -> String { String(format: "%04d-%02d-%02d", key / 10000, (key / 100) % 100, key % 100) }
    if jsonMode {
        let json = JSONValue.object([
            ("schema_version", .int(StatsExport.jsonSchemaVersion)),
            ("generated_at", .string(StatsExport.timestamp(now, timeZone: calendar.timeZone))),
            ("running", .bool(running != nil)),
            ("pid", running.map { .int(Int($0.processIdentifier)) } ?? .null),
            ("app_version", info.version.map(JSONValue.string) ?? .null),
            ("app_build", info.build.map(JSONValue.string) ?? .null),
            ("app_path", info.appPath.map(JSONValue.string) ?? .null),
            ("database", .object([
                ("path", .string(url.path)), ("exists", .bool(exists)), ("size_bytes", .int(Int(size))),
                ("schema_version", schema.map(JSONValue.int) ?? .null),
            ])),
            ("recorded_range", range.map { .object([("first_day", .string(day($0.first))), ("last_day", .string(day($0.last)))]) } ?? .null),
            ("total_all_time", .int(total)),
            ("paused", .bool(paused)),
            ("paused_since", pausedSince.map { .string(StatsExport.timestamp($0, timeZone: calendar.timeZone)) } ?? .null),
            ("excluded_apps", .array(excluded.map(JSONValue.string))),
            ("retention_months", retention > 0 ? .int(retention) : .null),
            ("timezone", .string(calendar.timeZone.identifier)),
        ])
        writeOut(json.render(pretty: true))
        return
    }
    let rows: [[String]] = [
        ["梭影", running.map { style("运行中", "32") + dim("（pid \($0.processIdentifier)）") } ?? style("未运行", "33")],
        ["版本", info.version.map { "\($0)（\(info.build ?? "–")）" } ?? "–"],
        ["数据库", exists ? url.path : url.path + style("（不存在）", "33")],
        ["大小", exists ? ByteCountFormatter.string(fromByteCount: size, countStyle: .file) : "–"],
        ["记录范围", range.map { "\(day($0.first)) 至 \(day($0.last))" } ?? "暂无记录"],
        ["累计切换", formatCount(total) + " 次"],
        ["记录状态", paused ? style("已暂停", "33") + (pausedSince.map { dim("（自 \(StatsExport.timestamp($0, timeZone: calendar.timeZone))）") } ?? "") : "正在记录"],
        ["排除的 App", excluded.isEmpty ? "无" : excluded.joined(separator: ", ")],
        ["保留时长", retention > 0 ? "\(retention) 个月" : "永久"],
    ]
    writeOut(rows.map { pad(dim($0[0]), useColor ? 10 + 8 : 10) + "  " + $0[1] }.joined(separator: "\n"))
}

// MARK: - 帮助

let mainHelp = """
suoying：读取梭影（macOS 窗口切换器）的切换统计，只读、只在本机。

用法：
  suoying stats  [--period day|week|month] [--date YYYY-MM-DD] [--app BUNDLE_ID]
                 [--top N] [--by app|trigger|confirm|hour|day] [--compare] [--json]
  suoying stats export --format csv|json [--kind detail|summary] [--period ...] [--date ...]
                 [--app BUNDLE_ID] [--output 文件]
  suoying apps   [--period day|week|month|all] [--date ...] [--json]
  suoying status [--json]
  suoying --version | --help

输出：终端里是对齐的表格；标准输出不是终端（管道、Agent 调用）或加 --json 时输出 JSON。
     --no-color 或环境变量 NO_COLOR 关闭颜色。
退出码：0 成功；1 一般错误；2 参数错误；3 数据库不存在或无法读取；4 指定的 --app 没有记录。

示例：
  suoying stats --period week --top 5
  suoying stats --period day --by hour --json
  suoying stats --period month --app com.google.Chrome --compare
"""

let statsHelp = """
suoying stats：某个周期的切换统计。

  --period day|week|month   周期，默认 week（周一起始）
  --date YYYY-MM-DD         周期里的任意一天，默认今天
  --app BUNDLE_ID           只看某个 App（来源、去向、时段）
  --top N                   列出前 N 个 App，默认 10
  --by app|trigger|confirm|hour|day   终端表格按什么分组，默认 app（JSON 总是包含全部分组）
  --compare                 附带每个 App 上一周期的次数与涨跌
  --json                    强制输出 JSON

示例：
  suoying stats
  suoying stats --period day --by hour
  suoying stats --period week --date 2026-11-30 --top 3 --json
"""

let exportHelp = """
suoying stats export：导出数据。

  --format csv|json         默认 csv（UTF-8 带 BOM）
  --kind detail|summary     CSV 内容：明细（日期、小时、App、触发、确认、次数）或汇总（App、次数、占比），默认 detail
  --period / --date / --app 同 suoying stats
  --output 文件              写入文件；不给时输出到标准输出

示例：
  suoying stats export --format csv --period month --output ~/Desktop/switches.csv
  suoying stats export --format json --period week > week.json
"""

let appsHelp = """
suoying apps：列出出现过的 App（bundle id、显示名、次数）。

  --period day|week|month|all   默认 week；all 为全部记录
  --date YYYY-MM-DD
  --json

示例：
  suoying apps
  suoying apps --period all --json
"""

let statusHelp = """
suoying status：梭影是否在运行、数据库路径与大小、记录范围、是否暂停记录、版本。

示例：
  suoying status
  suoying status --json
"""

// MARK: - 入口

let options: Options
do {
    options = try Options(Array(CommandLine.arguments.dropFirst()))
} catch let error as CLIError {
    fail(error)
} catch {
    fail(CLIError(exit: .usage, code: "invalid_argument", message: "\(error)"))
}
if options.has("--json") { jsonMode = true }
if options.has("--no-color") { useColor = false }

if options.has("--version") {
    let info = enclosingAppInfo()
    let version = info.version.map { "\($0) (\(info.build ?? "–"))" } ?? "未知"
    if options.has("--json") {
        writeOut(JSONValue.object([("version", .string(info.version ?? "")), ("build", .string(info.build ?? ""))]).render(pretty: false))
    } else {
        writeOut("suoying \(version)")
    }
    exit(0)
}

switch options.command.first {
case nil:
    writeOut(mainHelp)
    exit(options.has("--help") ? 0 : 2)
case "stats":
    if options.has("--help") { writeOut(options.command.dropFirst().first == "export" ? exportHelp : statsHelp); exit(0) }
    runStats(options)
case "apps":
    if options.has("--help") { writeOut(appsHelp); exit(0) }
    runApps(options)
case "status":
    if options.has("--help") { writeOut(statusHelp); exit(0) }
    runStatus(options)
case "help":
    writeOut(mainHelp)
default:
    fail(CLIError(exit: .usage, code: "invalid_argument", message: "未知命令：\(options.command[0])。用 suoying --help 查看用法"))
}
exit(0)
