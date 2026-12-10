import Foundation
import SQLite3

/// `stats.sqlite` 的读写。App 以读写方式打开（WAL），命令行工具只读打开。
///
/// 只存聚合，不存逐条事件，也不存窗口标题。所有方法同步执行，调用方自己放到串行队列上。
///
/// 结构版本：
/// - 1：`hourly`、`pair_daily`、`app_meta`、`settings`、`pause_log`。
/// - 2：新增 `dwell_hourly`（每个 App 每小时在前台的毫秒数与切入次数）。旧库打开时 `CREATE TABLE IF NOT EXISTS` 补表，
///   已有表与数据不动。命令行只读打开、不迁移，读新表前先判断表在不在。
public final class StatsStore {
    public enum Mode: Sendable {
        case readWrite
        case readOnly
    }

    public enum StoreError: Error, CustomStringConvertible {
        case notFound(String)
        case open(String)
        case sql(String)

        public var description: String {
            switch self {
            case .notFound(let path): return "数据库不存在：\(path)"
            case .open(let message): return "无法打开数据库：\(message)"
            case .sql(let message): return "数据库查询失败：\(message)"
            }
        }
    }

    /// 一段暂停记录的时间。`end == nil` 表示仍在暂停。
    public struct PauseRange: Equatable, Sendable {
        public let start: Date
        public let end: Date?

        public init(start: Date, end: Date?) {
            self.start = start
            self.end = end
        }
    }

    public struct AppMeta: Equatable, Sendable {
        public let bundleID: String
        public let name: String
        public let lastSeen: Date
    }

    public static let schemaVersion = 2
    /// settings 里的键：从哪一天（yyyymmdd）起记录所有方式的切换。之前的日子只有经梭影的切换。没有这个键表示还没运行过新版本。
    public static let allSwitchesSinceKey = "all_switches_since"
    /// settings 里的键：从哪一天起同一个 App 内的窗口切换也记录所有方式（不经梭影的由 AX 焦点窗口变化判定）。
    public static let windowSwitchesSinceKey = "window_switches_since"

    /// `~/Library/Application Support/Suoying/stats.sqlite`。命令行工具与 App 用同一个路径。
    /// 环境变量 `SUOYING_STATS_DB` 可以指向另一份数据库（只用于开发与测试，不影响正常使用）。
    public static var defaultURL: URL {
        if let override = ProcessInfo.processInfo.environment["SUOYING_STATS_DB"], !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Suoying", isDirectory: true).appendingPathComponent("stats.sqlite")
    }

    public let url: URL
    public let mode: Mode
    private var db: OpaquePointer?

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(url: URL = StatsStore.defaultURL, mode: Mode) throws {
        self.url = url
        self.mode = mode
        let flags: Int32
        switch mode {
        case .readOnly:
            guard FileManager.default.fileExists(atPath: url.path) else { throw StoreError.notFound(url.path) }
            flags = SQLITE_OPEN_READONLY
        case .readWrite:
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        }
        var handle: OpaquePointer?
        let rc = sqlite3_open_v2(url.path, &handle, flags | SQLITE_OPEN_FULLMUTEX, nil)
        guard rc == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "code \(rc)"
            sqlite3_close(handle)
            throw StoreError.open(message)
        }
        db = handle
        sqlite3_busy_timeout(handle, 2000)
        if mode == .readWrite {
            try execute("PRAGMA journal_mode=WAL")
            try execute("PRAGMA synchronous=NORMAL")
            try migrate()
        }
    }

    deinit {
        sqlite3_close(db)
    }

    // MARK: 结构

    private func migrate() throws {
        try execute("""
        CREATE TABLE IF NOT EXISTS hourly(
            day INTEGER NOT NULL, hour INTEGER NOT NULL, bundle TEXT NOT NULL,
            "trigger" INTEGER NOT NULL, confirm INTEGER NOT NULL, same_app INTEGER NOT NULL,
            count INTEGER NOT NULL,
            PRIMARY KEY(day, hour, bundle, "trigger", confirm, same_app)) WITHOUT ROWID;
        CREATE TABLE IF NOT EXISTS pair_daily(
            day INTEGER NOT NULL, from_bundle TEXT NOT NULL, to_bundle TEXT NOT NULL, count INTEGER NOT NULL,
            PRIMARY KEY(day, from_bundle, to_bundle)) WITHOUT ROWID;
        CREATE TABLE IF NOT EXISTS app_meta(bundle TEXT PRIMARY KEY, name TEXT NOT NULL, last_seen INTEGER NOT NULL);
        CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY, value TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS pause_log(started_at INTEGER NOT NULL, ended_at INTEGER);
        CREATE TABLE IF NOT EXISTS dwell_hourly(
            day INTEGER NOT NULL, hour INTEGER NOT NULL, bundle TEXT NOT NULL,
            duration_ms INTEGER NOT NULL, visits INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY(day, hour, bundle)) WITHOUT ROWID;
        """)
        try setSetting("schema_version", String(Self.schemaVersion))
    }

    // MARK: 写

    /// 把内存里攒的一批增量 upsert 进去（一个事务）。
    public func apply(_ batch: StatsBatch) throws {
        guard !batch.isEmpty else { return }
        try transaction {
            let hourly = try prepare("""
            INSERT INTO hourly(day,hour,bundle,"trigger",confirm,same_app,count) VALUES(?,?,?,?,?,?,?)
            ON CONFLICT(day,hour,bundle,"trigger",confirm,same_app) DO UPDATE SET count = count + excluded.count
            """)
            defer { sqlite3_finalize(hourly) }
            for (key, count) in batch.hourly {
                sqlite3_reset(hourly)
                sqlite3_bind_int64(hourly, 1, Int64(key.day))
                sqlite3_bind_int64(hourly, 2, Int64(key.hour))
                bind(hourly, 3, key.bundleID)
                sqlite3_bind_int64(hourly, 4, Int64(key.trigger.rawValue))
                sqlite3_bind_int64(hourly, 5, Int64(key.confirm.rawValue))
                sqlite3_bind_int64(hourly, 6, key.sameApp ? 1 : 0)
                sqlite3_bind_int64(hourly, 7, Int64(count))
                try step(hourly)
            }
            let pairs = try prepare("""
            INSERT INTO pair_daily(day,from_bundle,to_bundle,count) VALUES(?,?,?,?)
            ON CONFLICT(day,from_bundle,to_bundle) DO UPDATE SET count = count + excluded.count
            """)
            defer { sqlite3_finalize(pairs) }
            for (key, count) in batch.pairs {
                sqlite3_reset(pairs)
                sqlite3_bind_int64(pairs, 1, Int64(key.day))
                bind(pairs, 2, key.from)
                bind(pairs, 3, key.to)
                sqlite3_bind_int64(pairs, 4, Int64(count))
                try step(pairs)
            }
            let meta = try prepare("""
            INSERT INTO app_meta(bundle,name,last_seen) VALUES(?,?,?)
            ON CONFLICT(bundle) DO UPDATE SET name = excluded.name, last_seen = MAX(last_seen, excluded.last_seen)
            """)
            defer { sqlite3_finalize(meta) }
            for (bundle, value) in batch.apps {
                sqlite3_reset(meta)
                bind(meta, 1, bundle)
                bind(meta, 2, value.name)
                sqlite3_bind_int64(meta, 3, Int64(value.lastSeen.timeIntervalSince1970))
                try step(meta)
            }
            try applyDwell(batch)
        }
    }

    /// 停留时长：按 (天, 小时, App) 累加毫秒数与切入次数；只给 `app_meta` 补名字，不动 `last_seen`。
    private func applyDwell(_ batch: StatsBatch) throws {
        guard !batch.dwell.isEmpty else { return }
        let dwell = try prepare("""
        INSERT INTO dwell_hourly(day,hour,bundle,duration_ms,visits) VALUES(?,?,?,?,?)
        ON CONFLICT(day,hour,bundle) DO UPDATE SET
            duration_ms = duration_ms + excluded.duration_ms, visits = visits + excluded.visits
        """)
        defer { sqlite3_finalize(dwell) }
        for (key, value) in batch.dwell {
            sqlite3_reset(dwell)
            sqlite3_bind_int64(dwell, 1, Int64(key.day))
            sqlite3_bind_int64(dwell, 2, Int64(key.hour))
            bind(dwell, 3, key.bundleID)
            sqlite3_bind_int64(dwell, 4, Int64(value.milliseconds))
            sqlite3_bind_int64(dwell, 5, Int64(value.visits))
            try step(dwell)
        }
        let names = try prepare("""
        INSERT INTO app_meta(bundle,name,last_seen) VALUES(?,?,0)
        ON CONFLICT(bundle) DO UPDATE SET name = excluded.name
        """)
        defer { sqlite3_finalize(names) }
        for (bundle, name) in batch.dwellNames {
            sqlite3_reset(names)
            bind(names, 1, bundle)
            bind(names, 2, name)
            try step(names)
        }
    }

    public func setSetting(_ key: String, _ value: String?) throws {
        if let value {
            let statement = try prepare("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value = excluded.value")
            defer { sqlite3_finalize(statement) }
            bind(statement, 1, key)
            bind(statement, 2, value)
            try step(statement)
        } else {
            let statement = try prepare("DELETE FROM settings WHERE key = ?")
            defer { sqlite3_finalize(statement) }
            bind(statement, 1, key)
            try step(statement)
        }
    }

    /// 记一段暂停的开始或结束，`suoying status` 与 JSON 的 `paused_ranges` 用。
    public func notePause(_ paused: Bool, at date: Date) throws {
        let seconds = Int64(date.timeIntervalSince1970)
        if paused {
            let open = try queryInt("SELECT COUNT(*) FROM pause_log WHERE ended_at IS NULL") ?? 0
            guard open == 0 else { return }
            let statement = try prepare("INSERT INTO pause_log(started_at,ended_at) VALUES(?,NULL)")
            defer { sqlite3_finalize(statement) }
            sqlite3_bind_int64(statement, 1, seconds)
            try step(statement)
        } else {
            let statement = try prepare("UPDATE pause_log SET ended_at = ? WHERE ended_at IS NULL")
            defer { sqlite3_finalize(statement) }
            sqlite3_bind_int64(statement, 1, seconds)
            try step(statement)
        }
        try setSetting("paused", paused ? "1" : "0")
    }

    /// 清除全部统计（不动设置项）。
    public func deleteAll() throws {
        try transaction {
            try execute("""
            DELETE FROM hourly; DELETE FROM pair_daily; DELETE FROM dwell_hourly; DELETE FROM app_meta; DELETE FROM pause_log;
            """)
        }
        try? execute("VACUUM")
    }

    /// 清除某天（不含）之前的统计。保留时长与「清除某个时间段之前」共用。
    @discardableResult
    public func deleteBefore(day: Int) throws -> Int {
        var removed = 0
        try transaction {
            for table in ["hourly", "pair_daily", "dwell_hourly"] {
                let statement = try prepare("DELETE FROM \(table) WHERE day < ?")
                defer { sqlite3_finalize(statement) }
                sqlite3_bind_int64(statement, 1, Int64(day))
                try step(statement)
                removed += Int(sqlite3_changes(db))
            }
        }
        return removed
    }

    // MARK: 读

    public func setting(_ key: String) throws -> String? {
        guard try tableExists("settings") else { return nil }
        let statement = try prepare("SELECT value FROM settings WHERE key = ?")
        defer { sqlite3_finalize(statement) }
        bind(statement, 1, key)
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return text(statement, 0)
    }

    public func hourlyRows(fromDay: Int, toDay: Int) throws -> [HourlyRow] {
        guard try tableExists("hourly") else { return [] }
        let statement = try prepare("""
        SELECT day,hour,bundle,"trigger",confirm,same_app,count FROM hourly WHERE day BETWEEN ? AND ?
        """)
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, Int64(fromDay))
        sqlite3_bind_int64(statement, 2, Int64(toDay))
        var rows: [HourlyRow] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            rows.append(HourlyRow(
                day: Int(sqlite3_column_int64(statement, 0)),
                hour: Int(sqlite3_column_int64(statement, 1)),
                bundleID: text(statement, 2),
                trigger: SwitchTrigger(rawValue: Int(sqlite3_column_int64(statement, 3))) ?? .commandTab,
                confirm: SwitchConfirm(rawValue: Int(sqlite3_column_int64(statement, 4))) ?? .releaseModifier,
                sameApp: sqlite3_column_int64(statement, 5) != 0,
                count: Int(sqlite3_column_int64(statement, 6))
            ))
        }
        return rows
    }

    public func pairRows(fromDay: Int, toDay: Int) throws -> [PairRow] {
        guard try tableExists("pair_daily") else { return [] }
        let statement = try prepare("SELECT day,from_bundle,to_bundle,count FROM pair_daily WHERE day BETWEEN ? AND ?")
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, Int64(fromDay))
        sqlite3_bind_int64(statement, 2, Int64(toDay))
        var rows: [PairRow] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            rows.append(PairRow(
                day: Int(sqlite3_column_int64(statement, 0)),
                fromBundleID: text(statement, 1),
                toBundleID: text(statement, 2),
                count: Int(sqlite3_column_int64(statement, 3))
            ))
        }
        return rows
    }

    /// 停留时长。旧库（还没被新版梭影打开过）没有这张表，返回空。
    public func dwellRows(fromDay: Int, toDay: Int) throws -> [DwellRow] {
        guard try tableExists("dwell_hourly") else { return [] }
        let statement = try prepare("""
        SELECT day,hour,bundle,duration_ms,visits FROM dwell_hourly WHERE day BETWEEN ? AND ?
        """)
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, Int64(fromDay))
        sqlite3_bind_int64(statement, 2, Int64(toDay))
        var rows: [DwellRow] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            rows.append(DwellRow(
                day: Int(sqlite3_column_int64(statement, 0)),
                hour: Int(sqlite3_column_int64(statement, 1)),
                bundleID: text(statement, 2),
                milliseconds: Int(sqlite3_column_int64(statement, 3)),
                visits: Int(sqlite3_column_int64(statement, 4))
            ))
        }
        return rows
    }

    public func appMeta() throws -> [String: AppMeta] {
        guard try tableExists("app_meta") else { return [:] }
        let statement = try prepare("SELECT bundle,name,last_seen FROM app_meta")
        defer { sqlite3_finalize(statement) }
        var result: [String: AppMeta] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            let bundle = text(statement, 0)
            result[bundle] = AppMeta(
                bundleID: bundle,
                name: text(statement, 1),
                lastSeen: Date(timeIntervalSince1970: TimeInterval(sqlite3_column_int64(statement, 2)))
            )
        }
        return result
    }

    public func pauseRanges() throws -> [PauseRange] {
        guard try tableExists("pause_log") else { return [] }
        let statement = try prepare("SELECT started_at,ended_at FROM pause_log ORDER BY started_at")
        defer { sqlite3_finalize(statement) }
        var result: [PauseRange] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let start = Date(timeIntervalSince1970: TimeInterval(sqlite3_column_int64(statement, 0)))
            let end: Date? = sqlite3_column_type(statement, 1) == SQLITE_NULL
                ? nil : Date(timeIntervalSince1970: TimeInterval(sqlite3_column_int64(statement, 1)))
            result.append(PauseRange(start: start, end: end))
        }
        return result
    }

    /// 有记录的最早一天与最晚一天（切换次数与停留时长合起来算）。
    public func dayRange() throws -> (first: Int, last: Int)? {
        guard try tableExists("hourly") else { return nil }
        let source = try tableExists("dwell_hourly")
            ? "(SELECT day FROM hourly UNION ALL SELECT day FROM dwell_hourly)" : "hourly"
        let statement = try prepare("SELECT MIN(day), MAX(day) FROM \(source)")
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW, sqlite3_column_type(statement, 0) != SQLITE_NULL else { return nil }
        return (Int(sqlite3_column_int64(statement, 0)), Int(sqlite3_column_int64(statement, 1)))
    }

    public func totalCount() throws -> Int {
        guard try tableExists("hourly") else { return 0 }
        return try queryInt("SELECT COALESCE(SUM(count),0) FROM hourly") ?? 0
    }

    // MARK: SQLite 小工具

    private func tableExists(_ name: String) throws -> Bool {
        let statement = try prepare("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?")
        defer { sqlite3_finalize(statement) }
        bind(statement, 1, name)
        return sqlite3_step(statement) == SQLITE_ROW
    }

    private func queryInt(_ sql: String) throws -> Int? {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return Int(sqlite3_column_int64(statement, 0))
    }

    private func execute(_ sql: String) throws {
        var error: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &error) == SQLITE_OK else {
            let message = error.map { String(cString: $0) } ?? lastError
            sqlite3_free(error)
            throw StoreError.sql(message)
        }
    }

    private func transaction(_ body: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try body()
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StoreError.sql(lastError)
        }
        return statement
    }

    private func step(_ statement: OpaquePointer?) throws {
        let rc = sqlite3_step(statement)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else { throw StoreError.sql(lastError) }
    }

    private func bind(_ statement: OpaquePointer?, _ index: Int32, _ value: String) {
        sqlite3_bind_text(statement, index, value, -1, Self.transient)
    }

    private func text(_ statement: OpaquePointer?, _ index: Int32) -> String {
        guard let pointer = sqlite3_column_text(statement, index) else { return "" }
        return String(cString: pointer)
    }

    private var lastError: String { String(cString: sqlite3_errmsg(db)) }
}

/// 连接以 FULLMUTEX 打开；App 侧只在一个串行队列上使用。
extension StatsStore: @unchecked Sendable {}
