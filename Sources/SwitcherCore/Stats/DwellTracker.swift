import Foundation

/// 一段前台停留：某个 App 从 `start` 到 `end` 一直在前台。只在内存里短暂存在，落盘时已按小时汇总。
public struct DwellSegment: Equatable, Sendable {
    public let app: AppRef
    public let start: Date
    public let end: Date
    /// 这一段是不是从「切入」开始（前台 App 变成它）。定时结算后的续段、休眠或暂停后恢复的计时都不算切入。
    public let isVisit: Bool

    public init(app: AppRef, start: Date, end: Date, isVisit: Bool) {
        self.app = app
        self.start = start
        self.end = end
        self.isVisit = isVisit
    }

    public var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// 停留时长计时器（纯逻辑，便于单测）。
///
/// 口径：所有途径的前台切换（⌘Tab、Dock、点击窗口、Spotlight、⌘H、关窗等），不只是通过梭影的切换。
/// App 侧把 `NSWorkspace` 的前台变化、休眠 / 屏幕休眠 / 切换用户、暂停记录、排除名单和「最后一次操作时间」喂进来，
/// 这里决定哪段时间算到哪个 App 头上：
///
/// - 只有「没有任何暂停原因（`holds` 为空）、前台 App 已知、且不在排除名单」时才计时；
/// - 无操作达到 `idleThreshold`：从最后一次操作起不计（回溯截断），有操作后从那次操作起恢复；
///   例外：前台 App 持有阻止显示器休眠的电源断言（例如正在播放视频）时，键鼠空闲也照常计时；
/// - 锁屏、显示器休眠、系统睡眠、切换到别的用户：立即截断，解锁 / 唤醒后再恢复；
/// - 定时结算（`tick`）只结算到最后一次操作为止，之后的部分要等确认不是空闲再结算。
public struct DwellTracker: Sendable {
    /// 暂停计时的原因。可以同时有多个，全部解除才恢复。
    public enum Hold: Hashable, Sendable {
        case systemSleep
        case screensSleep
        case sessionInactive
        case screenLocked
        case idle
        case paused
    }

    /// 无操作多久算离开。属于产品口径，暂定 5 分钟。
    public static let idleThreshold: TimeInterval = 5 * 60

    private struct Open: Sendable {
        var app: AppRef
        var since: Date
        var isVisit: Bool
    }

    public private(set) var frontmost: AppRef?
    public private(set) var holds: Set<Hold>
    public private(set) var excluded: Set<String>
    private var open: Open?

    /// 启动时调用：当前前台 App 从 `date` 起计时（不算一次切入）。
    public init(frontmost: AppRef?, at date: Date, excluded: Set<String> = [], holds: Set<Hold> = []) {
        self.frontmost = frontmost
        self.excluded = excluded
        self.holds = holds
        startIfRunning(at: date, isVisit: false)
    }

    /// 正在计时的 App；没在计时为 nil。
    public var timingApp: AppRef? { open?.app }

    /// 前台 App 变了：结算上一个 App 的这段停留，新 App 从 `date` 起计时（算一次切入）。
    public mutating func activate(_ app: AppRef?, at date: Date) -> DwellSegment? {
        guard app?.bundleID != frontmost?.bundleID else { return nil }
        let closed = close(at: date)
        frontmost = app
        // 有 App 切到前台，多半是有人在操作：先解除空闲；如果其实仍然空闲，下一次 tick 会回溯截断成 0。
        holds.remove(.idle)
        startIfRunning(at: date, isVisit: true)
        return closed
    }

    /// 暂停计时（休眠、锁屏、暂停记录、空闲）。返回截到 `date` 的那段停留。
    public mutating func hold(_ reason: Hold, at date: Date) -> DwellSegment? {
        let closed = close(at: date)
        holds.insert(reason)
        return closed
    }

    /// 解除一个暂停原因；全部解除后当前前台 App 从 `date` 起重新计时（不算切入）。
    public mutating func release(_ reason: Hold, at date: Date) {
        guard holds.remove(reason) != nil else { return }
        startIfRunning(at: date, isVisit: false)
    }

    /// 排除名单变化：正在计时的 App 被排除就截断；前台 App 不再被排除就开始计时。
    public mutating func setExcluded(_ bundles: Set<String>, at date: Date) -> DwellSegment? {
        excluded = bundles
        var closed: DwellSegment?
        if let current = open, bundles.contains(current.app.bundleID) {
            closed = close(at: date)
        }
        startIfRunning(at: date, isVisit: false)
        return closed
    }

    /// 定时调用（App 每次落盘前）：处理空闲，并把正在进行的一段结算到最后一次操作为止。
    /// - Parameters:
    ///   - lastInput: 最后一次键盘、鼠标、触控板操作的时间。
    ///   - displaySleepPrevented: 前台 App 持有阻止显示器休眠的断言（见 `DisplaySleepAssertions`），视为一直在用。
    public mutating func tick(now: Date, lastInput: Date, displaySleepPrevented: Bool = false) -> DwellSegment? {
        let lastInput = displaySleepPrevented ? now : min(lastInput, now)
        if now.timeIntervalSince(lastInput) >= Self.idleThreshold {
            return holds.contains(.idle) ? nil : hold(.idle, at: lastInput)
        }
        release(.idle, at: lastInput)
        return settle(at: lastInput)
    }

    /// 把正在进行的一段结算到 `date`，同一个 App 接着计时（续段不算切入）。
    public mutating func settle(at date: Date) -> DwellSegment? {
        guard let current = open, date > current.since else { return nil }
        open = Open(app: current.app, since: date, isVisit: false)
        return DwellSegment(app: current.app, start: current.since, end: date, isVisit: current.isVisit)
    }

    // MARK: 内部

    private mutating func startIfRunning(at date: Date, isVisit: Bool) {
        guard open == nil, holds.isEmpty, let app = frontmost, !excluded.contains(app.bundleID) else { return }
        open = Open(app: app, since: date, isVisit: isVisit)
    }

    /// 结束当前一段。`date` 不晚于开始时间（例如回溯截断到更早的最后一次操作）时这段作废。
    private mutating func close(at date: Date) -> DwellSegment? {
        guard let current = open else { return nil }
        open = nil
        guard date > current.since else { return nil }
        return DwellSegment(app: current.app, start: current.since, end: date, isVisit: current.isVisit)
    }
}

/// 按小时切开后的一片停留。
public struct DwellSlice: Equatable, Sendable {
    public let day: Int
    public let hour: Int
    public let milliseconds: Int
}

/// 把一段停留按本地时间的整点切开（跨小时、跨午夜、夏令时都按日历算）。
public enum DwellSlicer {
    public static func slices(from start: Date, to end: Date, calendar: Calendar) -> [DwellSlice] {
        var result: [DwellSlice] = []
        var cursor = start
        while cursor < end {
            let next = min(hourEnd(after: cursor, calendar: calendar) ?? end, end)
            let milliseconds = Int((next.timeIntervalSince(cursor) * 1000).rounded())
            if milliseconds > 0 {
                result.append(DwellSlice(
                    day: DayKey.make(cursor, calendar: calendar),
                    hour: calendar.component(.hour, from: cursor),
                    milliseconds: milliseconds
                ))
            }
            cursor = next
        }
        return result
    }

    /// `date` 所在小时的结束时间；日历算不出或不往后走时返回 nil（调用方直接切到结尾，保证循环会结束）。
    private static func hourEnd(after date: Date, calendar: Calendar) -> Date? {
        guard let end = calendar.dateInterval(of: .hour, for: date)?.end, end > date else { return nil }
        return end
    }
}

/// 前台 App 是否持有阻止显示器休眠的电源断言（例如正在播放视频）。
/// App 侧用公开 API `IOPMCopyAssertionsByProcess` 取「pid → 断言属性」，交给这里判断。
public enum DisplaySleepAssertions {
    /// `kIOPMAssertionTypeKey`。
    public static let typeKey = "AssertType"
    /// `kIOPMAssertionOnBehalfOfPID`：WebKit 等由辅助进程代 App 持有断言时，指明实际的 App。
    public static let onBehalfOfKey = "AssertionOnBehalfOfPID"
    /// `kIOPMAssertionTypePreventUserIdleDisplaySleep` 与旧名 `kIOPMAssertionTypeNoDisplaySleep`。
    public static let preventingTypes: Set<String> = ["PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion"]

    public static func preventsDisplaySleep(pid: Int32, assertionsByPID: [Int32: [[String: Any]]]) -> Bool {
        assertionsByPID.contains { owner, assertions in
            assertions.contains { isPreventing($0) && heldFor(pid, owner: owner, assertion: $0) }
        }
    }

    static func isPreventing(_ assertion: [String: Any]) -> Bool {
        (assertion[typeKey] as? String).map(preventingTypes.contains) ?? false
    }

    static func heldFor(_ pid: Int32, owner: Int32, assertion: [String: Any]) -> Bool {
        owner == pid || (assertion[onBehalfOfKey] as? NSNumber)?.int32Value == pid
    }
}
