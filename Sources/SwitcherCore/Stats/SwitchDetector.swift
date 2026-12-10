import Foundation

/// 梭影提交了一次跨 App 的切换：先记下来，等前台真的变成目标 App 时再计数，并带上梭影的触发与确认方式。
public struct SwitcherCommit: Equatable, Sendable {
    public let targetBundleID: String
    public let trigger: SwitchTrigger
    public let confirm: SwitchConfirm
    public let date: Date

    public init(targetBundleID: String, trigger: SwitchTrigger, confirm: SwitchConfirm, date: Date) {
        self.targetBundleID = targetBundleID
        self.trigger = trigger
        self.confirm = confirm
        self.date = date
    }
}

/// 切换判定（纯逻辑）：前台 App 从 A 变成 B 就是一次 A → B，不论方式。
///
/// - 首次打开一个 App 并到前台也算一次（A → 新 App）；
/// - 前台 App 没变不在这里算；同一个 App 内的窗口切换（A → A）由 `WindowSwitchDetector` 与梭影的提交计数；
/// - 梭影自己的跨 App 切换也只在前台变化时计一次（`noteCommit` 只给这次变化补上触发与确认方式，不单独计数），不会重复；
/// - 锁屏界面、屏保这类系统进程（`ignoredBundleIDs`）当作没有发生，解锁回到原 App 不会凭空多出两次切换；
/// - 梭影的切换面板是不激活本 App 的浮动面板，正常不会让梭影成为前台 App；万一会话期间梭影被激活
///   （而且这次提交的目标不是梭影自己），也当作没有发生，不会出现「X → 梭影」「梭影 → Y」，只记 X → Y。
/// 暂停记录与排除名单由调用方再过一遍 `SwitchCountingPolicy`。
public struct SwitchDetector: Sendable {
    public enum Outcome: Equatable, Sendable {
        /// 当作没发生（系统进程、会话中梭影被短暂激活）：前台 App 不变，停留时长也不该切换。
        case ignored
        /// 前台变了，但不是一次切换（同一个 App，或之前不知道前台是谁）。
        case noSwitch
        case switched(SwitchRecord)
    }

    /// 梭影提交之后，多久之内前台变成目标 App 才算这次提交带来的。
    public static let commitWindow: TimeInterval = 3
    public static let ignoredBundleIDs: Set<String> = ["com.apple.loginwindow", "com.apple.ScreenSaver.Engine"]

    public let ownBundleID: String
    public private(set) var frontmost: AppRef?
    public private(set) var sessionActive = false
    private var pending: SwitcherCommit?

    public init(frontmost: AppRef?, ownBundleID: String) {
        self.frontmost = frontmost
        self.ownBundleID = ownBundleID
    }

    public mutating func beginSession() { sessionActive = true }
    public mutating func endSession() { sessionActive = false }

    /// 梭影提交了一次跨 App 切换（同 App 切窗由调用方直接计数，不走这里）。
    public mutating func noteCommit(_ commit: SwitcherCommit) {
        pending = commit
    }

    /// 前台 App 变了。
    public mutating func activate(_ app: AppRef?, at date: Date) -> Outcome {
        guard let app, !isTransient(app) else { return .ignored }
        let source = frontmost
        frontmost = app
        guard let source, source.bundleID != app.bundleID else { return .noSwitch }
        let commit = takeCommit(for: app.bundleID, at: date)
        return .switched(SwitchRecord(
            date: date, target: app, source: source,
            trigger: commit?.trigger ?? .other, confirm: commit?.confirm ?? .other
        ))
    }

    /// 休眠唤醒、解锁之后对齐前台 App，不计切换。
    public mutating func resync(_ app: AppRef?) {
        guard let app, !isTransient(app) else { return }
        frontmost = app
    }

    private func isTransient(_ app: AppRef) -> Bool {
        if Self.ignoredBundleIDs.contains(app.bundleID) { return true }
        return app.bundleID == ownBundleID && sessionActive && pending?.targetBundleID != ownBundleID
    }

    /// 取出与这次前台变化对应的梭影提交；过期或目标不符的作废。
    private mutating func takeCommit(for bundleID: String, at date: Date) -> SwitcherCommit? {
        guard let commit = pending else { return nil }
        let age = date.timeIntervalSince(commit.date)
        guard age <= Self.commitWindow, age >= -1 else {
            pending = nil
            return nil
        }
        guard commit.targetBundleID == bundleID else { return nil }
        pending = nil
        return commit
    }
}
