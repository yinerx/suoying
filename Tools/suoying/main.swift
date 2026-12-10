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

/// 不占列宽的字符：零宽空格、组合附加符号、变体选择符。
let zeroWidthRanges: [ClosedRange<UInt32>] = [0x200B...0x200B, 0x0300...0x036F, 0xFE0F...0xFE0F]
/// 占 2 列的字符：中日韩字符、全角符号、emoji。
let wideRanges: [ClosedRange<UInt32>] = [
    0x1100...0x115F, 0x2E80...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE4F,
    0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x1F300...0x1FAFF, 0x20000...0x3FFFD,
]

/// 终端显示宽度：中日韩字符与全角符号算 2 列。
func displayWidth(_ text: String) -> Int {
    text.unicodeScalars.reduce(0) { width, scalar in
        let v = scalar.value
        if zeroWidthRanges.contains(where: { $0.contains(v) }) { return width }
        return width + (wideRanges.contains(where: { $0.contains(v) }) ? 2 : 1)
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
                      message: "还没有统计数据库（\(url.path)）。打开梭影并切换几次 App 后再试。"))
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
    guard ["app", "trigger", "confirm", "hour", "day", "pairs", "dwell"].contains(by) else {
        fail(CLIError(exit: .usage, code: "invalid_argument", message: "--by 只能是 app、trigger、confirm、hour、day、pairs、dwell，收到：\(by)"))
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
    let extras = loadExtras(store: store, period: period, app: app)
    if jsonMode {
        writeOut(StatsExport.json(
            report, top: top, compare: options.has("--compare"), pausedRanges: pauses,
            pairGroups: extras.pairGroups, dwell: extras.dwell
        ).render(pretty: true))
        return
    }
    printStatsTable(report, by: by, top: top, compare: options.has("--compare"), pauses: pauses, extras: extras)
}

/// 统计页 ①、② 的数据：分方向的 App 对（前 10 组）与停留时长。加 `--app` 时只保留含这个 App 的。
struct StatsExtras {
    var pairGroups: [PairGroup]
    var dwell: [AppDwell]
}

func loadExtras(store: StatsStore, period: StatsPeriod, app: String?) -> StatsExtras {
    do {
        var groups = try StatsQuery.pairGroups(store: store, period: period)
        var dwell = try StatsQuery.dwell(store: store, period: period)
        if let app {
            groups = groups.filter { group in group.rows.contains { $0.from.bundleID == app } }
            dwell = dwell.filter { $0.bundleID == app }
        }
        return StatsExtras(pairGroups: Array(groups.prefix(10)), dwell: dwell)
    } catch {
        fail(CLIError(exit: .database, code: "database_unreadable", message: String(describing: error)))
    }
}

func printStatsTable(_ report: StatsReport, by: String, top: Int?, compare: Bool, pauses: [StatsStore.PauseRange], extras: StatsExtras) {
    var lines = statsHeader(report, pauses: pauses)
    switch by {
    case "trigger": lines.append(triggerTable(report))
    case "confirm": lines.append(confirmTable(report))
    case "hour": lines.append(hourTable(report))
    case "day": lines.append(dayTable(report))
    case "pairs": lines.append(pairsTable(extras.pairGroups))
    case "dwell": lines.append(dwellTable(extras.dwell))
    default: lines += appTables(report, top: top, compare: compare)
    }
    writeOut(lines.joined(separator: "\n"))
}

func statsHeader(_ report: StatsReport, pauses: [StatsStore.PauseRange]) -> [String] {
    let title = report.appFilter.map { id in "\(report.apps.first { $0.bundleID == id }?.name ?? id) 的切换统计" } ?? "梭影切换统计"
    var lines = [bold(title) + "  " + dim(periodLabel(report.period))]
    let previous = Formatters.previousName(report.period.kind) + (report.previousIsPartial ? "同期" : "")
    lines.append("总切换 \(bold(formatCount(report.total))) 次 · 日均 \(String(format: "%.1f", report.dailyAverage)) · 较\(previous) \(changeText(report.change))（\(formatCount(report.previousTotal)) 次）· 同应用切窗 \(formatCount(report.sameAppCount)) 次")
    if pauses.contains(where: { $0.end == nil }) {
        lines.append(style("⏸ 统计当前已暂停", "33"))
    }
    lines.append("")
    return lines
}

func shareText(_ count: Int, of total: Int) -> String {
    percent(total > 0 ? Double(count) / Double(total) : 0)
}

func barText(_ value: Int, max maxValue: Int) -> String {
    String(repeating: "▇", count: Int((Double(value) / Double(max(maxValue, 1)) * 30).rounded()))
}

func triggerTable(_ report: StatsReport) -> String {
    table(["触发方式", "次数", "占比"], SwitchTrigger.allCases.map { t in
        let count = report.triggers[t] ?? 0
        return [t.label, formatCount(count), shareText(count, of: report.total)]
    }, rightAligned: [1, 2])
}

func confirmTable(_ report: StatsReport) -> String {
    table(["确认方式", "次数", "占比"], SwitchConfirm.allCases.map { c in
        let count = report.confirms[c] ?? 0
        return [c.label, formatCount(count), shareText(count, of: report.total)]
    }, rightAligned: [1, 2])
}

func hourTable(_ report: StatsReport) -> String {
    let maxValue = report.hours.max() ?? 0
    return table(["时段", "次数", ""], report.hours.enumerated().map { hour, count in
        [String(format: "%02d:00", hour), formatCount(count), barText(count, max: maxValue)]
    }, rightAligned: [1])
}

func dayTable(_ report: StatsReport) -> String {
    guard report.period.kind != .day else {
        return table(["日期", "次数", ""], [[StatsExport.dayString(report.period.start, calendar: calendar), formatCount(report.total), ""]], rightAligned: [1])
    }
    let maxValue = report.buckets.map(\.total).max() ?? 0
    let rows = report.buckets.map { bucket in
        ["\(StatsExport.dayString(bucket.start, calendar: calendar)) \(Formatters.weekday(bucket.start, calendar: calendar))",
         formatCount(bucket.total), barText(bucket.total, max: maxValue)]
    }
    return table(["日期", "次数", ""], rows, rightAligned: [1])
}

/// 分方向的 App 对：每对两行，各自计数，不合计；同一个 App 内的窗口切换单独一行（目标写「App 内切换窗口」）。
func pairsTable(_ groups: [PairGroup]) -> String {
    guard !groups.isEmpty else { return dim("这个周期还没有切换记录。") }
    let rows = groups.flatMap { group in group.rows.map(pairRow) }
    return table(["来源", "", "目标", "次数"], rows, rightAligned: [3])
}

func pairRow(_ pair: DirectedPair) -> [String] {
    let target = pair.from == pair.to ? "（App 内切换窗口）" : truncate(pair.to.name, 20)
    return [truncate(pair.from.name, 20), "→", target, formatCount(pair.count)]
}

/// 每个 App 的停留时长（所有方式切到前台的时间）。
func dwellTable(_ dwell: [AppDwell]) -> String {
    guard !dwell.isEmpty else { return dim("这个周期还没有停留时长记录。") }
    let rows = dwell.map { [truncate($0.name, 24), truncate($0.bundleID, 34), DwellFormat.text(milliseconds: $0.milliseconds)] }
    return table(["App", "Bundle ID", "停留时长"], rows, rightAligned: [2])
        + "\n" + dim("停留时长包括所有切到前台的方式；锁屏、显示器休眠、系统睡眠、暂停记录期间不计；键鼠无操作满 5 分钟不计，前台 App 阻止显示器休眠（如播放视频）时照常计。")
}

func appTables(_ report: StatsReport, top: Int?, compare: Bool) -> [String] {
    if let app = report.appFilter {
        var lines = [
            table(["从哪里切来", "次数", "占比"], report.sources.map { flowRow($0, app: app) }, rightAligned: [1, 2]),
            "",
            table(["切走之后去哪", "次数", "占比"], report.destinations.map { flowRow($0, app: app) }, rightAligned: [1, 2]),
        ]
        if report.sources.contains(where: { $0.bundleID == app }) || report.destinations.contains(where: { $0.bundleID == app }) {
            lines.append(dim("「App 内切换窗口」是同一批次数：每次在这个 App 内换窗口，既是从它切来，也是切到它，两边各列一次。"))
        }
        return lines
    }
    var lines = appRanking(report, top: top, compare: compare)
    if let pair = report.pairs.first {
        lines.append("")
        lines.append("最常往返：" + pairText(pair) + "，共 \(formatCount(pair.count)) 次")
    }
    if let peak = report.peak {
        lines.append("最忙时段：\(Formatters.weekdayNames[peak.weekday]) \(peak.hour):00 至 \(peak.hour + 1):00（\(formatCount(peak.count)) 次）")
    }
    return lines
}

/// 来源 / 去向的一行：这个 App 自己（a → a）写「↻ App 内切换窗口」。
func flowRow(_ entry: AppCount, app: String) -> [String] {
    let name = entry.bundleID == app ? "↻ App 内切换窗口" : truncate(entry.name, 28)
    return [name, formatCount(entry.count), percent(entry.share)]
}

func pairText(_ pair: PairCount) -> String {
    pair.isSameApp ? "\(pair.first.name) ↻ App 内切换窗口" : "\(pair.first.name) ⇄ \(pair.second.name)"
}

func appRanking(_ report: StatsReport, top: Int?, compare: Bool) -> [String] {
    let apps = top.map { Array(report.apps.prefix($0)) } ?? report.apps
    guard !apps.isEmpty else { return [dim("这个周期还没有切换记录。")] }
    var header = ["#", "App", "Bundle ID", "次数", "占比"]
    if compare { header += ["上期", "涨跌"] }
    let rows: [[String]] = apps.enumerated().map { index, app in
        var row = [String(index + 1), truncate(app.name, 24), truncate(app.bundleID, 34), formatCount(app.count), percent(app.share)]
        if compare { row += [app.previousCount.map(formatCount) ?? "–", changeText(app.change)] }
        return row
    }
    var lines = [table(header, rows, rightAligned: compare ? [0, 3, 4, 5, 6] : [0, 3, 4])]
    if report.apps.count > apps.count {
        let rest = report.apps.dropFirst(apps.count)
        lines.append(dim("其他 \(rest.count) 个 App，共 \(formatCount(rest.reduce(0) { $0 + $1.count })) 次"))
    }
    return lines
}

func runExport(_ options: Options) {
    let format = options.value("--format") ?? "csv"
    guard ["csv", "json"].contains(format) else {
        fail(CLIError(exit: .usage, code: "invalid_argument", message: "--format 只能是 csv 或 json，收到：\(format)"))
    }
    let kind = options.value("--kind") ?? "detail"
    guard ["detail", "summary", "dwell"].contains(kind) else {
        fail(CLIError(exit: .usage, code: "invalid_argument", message: "--kind 只能是 detail、summary 或 dwell，收到：\(kind)"))
    }
    let period = parsePeriod(options)!
    let store = openStore()
    let app = options.value("--app")
    let text: String
    do {
        text = try format == "json"
            ? exportJSON(store: store, period: period, app: app)
            : exportCSV(store: store, period: period, app: app, kind: kind)
    } catch {
        fail(CLIError(exit: .database, code: "database_unreadable", message: String(describing: error)))
    }
    writeExport(text, output: options.value("--output"))
}

func exportJSON(store: StatsStore, period: StatsPeriod, app: String?) throws -> String {
    let report = try StatsQuery.report(store: store, period: period, now: now, appFilter: app)
    let extras = loadExtras(store: store, period: period, app: app)
    return StatsExport.json(
        report, top: nil, compare: true, pausedRanges: try store.pauseRanges(),
        pairGroups: extras.pairGroups, dwell: extras.dwell
    ).render(pretty: true) + "\n"
}

/// `detail`：切换明细；`summary`：每个 App 的合计；`dwell`：停留时长明细（日期、小时、App、停留秒数、切入次数）。
func exportCSV(store: StatsStore, period: StatsPeriod, app: String?, kind: String) throws -> String {
    let names = try store.appMeta().mapValues(\.name)
    switch kind {
    case "summary":
        return StatsExport.summaryCSV(try StatsQuery.report(store: store, period: period, now: now))
    case "dwell":
        var rows = try store.dwellRows(fromDay: period.firstDayKey, toDay: period.lastDayKey)
        if let app { rows = rows.filter { $0.bundleID == app } }
        return StatsExport.dwellCSV(rows: rows, names: names, calendar: calendar)
    default:
        var rows = try store.hourlyRows(fromDay: period.firstDayKey, toDay: period.lastDayKey)
        if let app { rows = rows.filter { $0.bundleID == app } }
        return StatsExport.detailCSV(rows: rows, names: names, calendar: calendar)
    }
}

func writeExport(_ text: String, output: String?) {
    if let output {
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

/// `suoying status` 要报告的内容。
struct StatusInfo {
    var url = StatsStore.defaultURL
    var exists = false
    var running: NSRunningApplication?
    var app: (version: String?, build: String?, appPath: String?) = (nil, nil, nil)
    var paused = false
    var pausedSince: Date?
    var range: (first: Int, last: Int)?
    var total = 0
    var schema: Int?
    /// 从哪一天起记录所有方式的切换（yyyymmdd）；之前只有经梭影的切换。
    var allSwitchesSince: Int?
    /// 从哪一天起同一个 App 内的窗口切换也记录所有方式（yyyymmdd）；之前只有经梭影的。
    var windowSwitchesSince: Int?
    var size: Int64 = 0
    var excluded: [String] = []
    var retention = 0
}

func collectStatus() -> StatusInfo {
    var info = StatusInfo()
    info.exists = FileManager.default.fileExists(atPath: info.url.path)
    info.running = NSRunningApplication.runningApplications(withBundleIdentifier: appBundleID).first
    // 梭影在运行时报告正在运行的那一份（可能与命令行工具所在的 App 不是同一个版本），否则报告命令行工具所在的 App。
    info.app = info.running?.bundleURL.map { appInfo(contents: $0.appendingPathComponent("Contents")) } ?? enclosingAppInfo()
    if info.exists, let store = try? StatsStore(url: info.url, mode: .readOnly) {
        readDatabaseStatus(store, into: &info)
    }
    let defaults = UserDefaults(suiteName: appBundleID)
    info.excluded = defaults?.stringArray(forKey: "statsExcludedBundles") ?? []
    info.retention = defaults?.integer(forKey: "statsRetentionMonths") ?? 0
    return info
}

func readDatabaseStatus(_ store: StatsStore, into info: inout StatusInfo) {
    info.paused = ((try? store.setting("paused")) ?? nil) == "1"
    info.pausedSince = ((try? store.pauseRanges()) ?? []).last { $0.end == nil }?.start
    info.range = (try? store.dayRange()) ?? nil
    info.total = (try? store.totalCount()) ?? 0
    info.schema = ((try? store.setting("schema_version")) ?? nil).flatMap(Int.init)
    info.allSwitchesSince = ((try? store.setting(StatsStore.allSwitchesSinceKey)) ?? nil).flatMap(Int.init)
    info.windowSwitchesSince = ((try? store.setting(StatsStore.windowSwitchesSinceKey)) ?? nil).flatMap(Int.init)
    for suffix in ["", "-wal"] {
        let attrs = try? FileManager.default.attributesOfItem(atPath: info.url.path + suffix)
        info.size += (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }
}

func dayText(_ key: Int) -> String { String(format: "%04d-%02d-%02d", key / 10000, (key / 100) % 100, key % 100) }

func timeText(_ date: Date) -> String { StatsExport.timestamp(date, timeZone: calendar.timeZone) }

func runStatus(_ options: Options) {
    let info = collectStatus()
    if jsonMode {
        writeOut(statusJSON(info).render(pretty: true))
    } else {
        writeOut(statusTable(info))
    }
}

func statusJSON(_ info: StatusInfo) -> JSONValue {
    JSONValue.object([
        ("schema_version", .int(StatsExport.jsonSchemaVersion)),
        ("generated_at", .string(timeText(now))),
        ("running", .bool(info.running != nil)),
        ("pid", info.running.map { .int(Int($0.processIdentifier)) } ?? .null),
        ("app_version", info.app.version.map(JSONValue.string) ?? .null),
        ("app_build", info.app.build.map(JSONValue.string) ?? .null),
        ("app_path", info.app.appPath.map(JSONValue.string) ?? .null),
        ("database", .object([
            ("path", .string(info.url.path)), ("exists", .bool(info.exists)), ("size_bytes", .int(Int(info.size))),
            ("schema_version", info.schema.map(JSONValue.int) ?? .null),
        ])),
        ("recorded_range", info.range.map { .object([("first_day", .string(dayText($0.first))), ("last_day", .string(dayText($0.last)))]) } ?? .null),
        ("total_all_time", .int(info.total)),
        ("all_switches_since", info.allSwitchesSince.map { .string(dayText($0)) } ?? .null),
        ("window_switches_since", info.windowSwitchesSince.map { .string(dayText($0)) } ?? .null),
        ("paused", .bool(info.paused)),
        ("paused_since", info.pausedSince.map { .string(timeText($0)) } ?? .null),
        ("excluded_apps", .array(info.excluded.map(JSONValue.string))),
        ("retention_months", info.retention > 0 ? .int(info.retention) : .null),
        ("timezone", .string(calendar.timeZone.identifier)),
    ])
}

func statusTable(_ info: StatusInfo) -> String {
    let path = info.url.path
    let pausedText = style("已暂停", "33") + (info.pausedSince.map { dim("（自 \(timeText($0))）") } ?? "")
    let rows: [[String]] = [
        ["梭影", info.running.map { style("运行中", "32") + dim("（pid \($0.processIdentifier)）") } ?? style("未运行", "33")],
        ["版本", info.app.version.map { "\($0)（\(info.app.build ?? "–")）" } ?? "–"],
        ["数据库", info.exists ? path : path + style("（不存在）", "33")],
        ["大小", info.exists ? ByteCountFormatter.string(fromByteCount: info.size, countStyle: .file) : "–"],
        ["记录范围", info.range.map { "\(dayText($0.first)) 至 \(dayText($0.last))" } ?? "暂无记录"],
        ["累计切换", formatCount(info.total) + " 次"],
        ["所有方式", info.allSwitchesSince.map { "自 \(dayText($0)) 起记录所有方式的切换，之前只有经梭影的" } ?? "还没有运行过记录所有方式切换的梭影"],
        ["App 内换窗口", info.windowSwitchesSince.map { "自 \(dayText($0)) 起包括不经梭影的，之前只有经梭影的" } ?? "还没有运行过记录所有方式切换的梭影"],
        ["记录状态", info.paused ? pausedText : "正在记录"],
        ["排除的 App", info.excluded.isEmpty ? "无" : info.excluded.joined(separator: ", ")],
        ["保留时长", info.retention > 0 ? "\(info.retention) 个月" : "永久"],
    ]
    return rows.map { pad(dim($0[0]), useColor ? 10 + 8 : 10) + "  " + $0[1] }.joined(separator: "\n")
}

// MARK: - 帮助

let mainHelp = """
suoying：读取梭影（macOS 窗口切换器）的切换统计，只读、只在本机。

用法：
  suoying stats  [--period day|week|month] [--date YYYY-MM-DD] [--app BUNDLE_ID]
                 [--top N] [--by app|trigger|confirm|hour|day|pairs|dwell] [--compare] [--json]
  suoying stats export --format csv|json [--kind detail|summary|dwell] [--period ...] [--date ...]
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
  --by app|trigger|confirm|hour|day|pairs|dwell
                            终端表格按什么分组，默认 app（JSON 总是包含全部分组）
                            pairs：分方向的 App 对；dwell：每个 App 的停留时长
  --compare                 附带每个 App 上一周期的次数与涨跌
  --json                    强制输出 JSON

示例：
  suoying stats
  suoying stats --period day --by hour
  suoying stats --period week --by dwell
  suoying stats --period week --date 2026-11-30 --top 3 --json
"""

let exportHelp = """
suoying stats export：导出数据。

  --format csv|json         默认 csv（UTF-8 带 BOM）
  --kind detail|summary|dwell
                            CSV 内容：明细（日期、小时、App、触发、确认、次数）、汇总（App、次数、占比）
                            或停留时长（日期、小时、App、停留秒数、切入次数），默认 detail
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
