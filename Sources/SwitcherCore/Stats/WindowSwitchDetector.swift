import Foundation

/// 一次「前台 App 的焦点窗口变了」（AX `kAXFocusedWindowChangedNotification`）。App 侧在 AX 线程上采好再交给主线程。
public struct WindowFocusSample: Equatable, Sendable {
    public let pid: Int32
    /// 窗口身份（与 `WindowIdentity` 同一套：AX 元素的 CFHash）。
    public let window: WindowIdentity
    public let role: String?
    public let subrole: String?
    /// 这扇窗口已经在窗口列表里（不是刚创建的）。新窗口的列表刷新有 0.3 秒合并延迟，刚建的窗口在这里是 false。
    public let isKnownWindow: Bool
    /// 之前聚焦的那扇窗口已经关闭或最小化（焦点是被动挪过来的）。
    public let previousWindowGone: Bool
    public let date: Date

    public init(
        pid: Int32, window: WindowIdentity, role: String?, subrole: String?,
        isKnownWindow: Bool, previousWindowGone: Bool, date: Date
    ) {
        self.pid = pid
        self.window = window
        self.role = role
        self.subrole = subrole
        self.isKnownWindow = isKnownWindow
        self.previousWindowGone = previousWindowGone
        self.date = date
    }
}

/// 同一个 App 内的窗口切换（a → a），包括不经梭影的（系统 ⌘`、点击同一 App 的另一扇窗口、窗口菜单等）。纯逻辑。
///
/// 只在下面这些条件都满足时算一次：
/// - 是前台 App 的焦点窗口变了（后台 App 的焦点变化不算）；
/// - 新的焦点窗口是标准窗口（AXWindow / AXStandardWindow）。sheet、popover、浮动面板、对话框、提示框都不是，
///   它们多半是 App 自己弹出来的，不是用户在窗口之间切换；从对话框回到原来的窗口也不算；
/// - 和这个 App 上一扇标准焦点窗口不是同一扇；
/// - 不是 App 切换带来的重新聚焦：前台 App 变化前后 `activationSettle` 秒内的焦点变化只记下、不计数
///   （AX 通知与 NSWorkspace 通知先后不定，所以前后都算；App 侧把每次采样延迟这么久再判断）；
/// - 不是新建窗口（还不在窗口列表里），也不是因为上一扇窗口关闭或最小化而被动挪过来的焦点；
/// - 不是梭影自己刚完成的同应用切窗（那次已经按梭影的提交计过，`noteSwitcherWindow` 记下，焦点变化到这扇窗口时抵掉）。
public struct WindowSwitchDetector: Sendable {
    public static let activationSettle: TimeInterval = 0.6
    /// 梭影提交之后，多久之内焦点到这扇窗口算这次提交带来的。
    public static let switcherWindow: TimeInterval = 3
    public static let countedRoles: Set<String> = ["AXWindow"]
    public static let countedSubroles: Set<String> = ["AXStandardWindow"]

    private struct SwitcherNote: Sendable {
        let window: WindowIdentity
        let date: Date
    }

    private var lastWindow: [Int32: WindowIdentity] = [:]
    private var activatedAt: [Int32: Date] = [:]
    private var switcherNote: SwitcherNote?

    public init() {}

    /// 前台 App 变成了 `pid`。
    public mutating func appActivated(pid: Int32, at date: Date) {
        activatedAt[pid] = date
    }

    /// 梭影刚完成一次同应用切窗（已经计数），随后焦点变到这扇窗口时不再计。
    public mutating func noteSwitcherWindow(_ window: WindowIdentity, at date: Date) {
        switcherNote = SwitcherNote(window: window, date: date)
    }

    /// 焦点窗口变了。返回 true 表示算一次 a → a。
    public mutating func focusChanged(_ sample: WindowFocusSample, isFrontmost: Bool) -> Bool {
        guard isFrontmost, Self.isStandardWindow(sample) else { return false }
        let previous = lastWindow[sample.pid]
        lastWindow[sample.pid] = sample.window
        guard let previous, previous != sample.window else { return false }
        if consumeSwitcherNote(for: sample) { return false }
        return !isPassive(sample)
    }

    public static func isStandardWindow(_ sample: WindowFocusSample) -> Bool {
        guard let role = sample.role, let subrole = sample.subrole else { return false }
        return countedRoles.contains(role) && countedSubroles.contains(subrole)
    }

    /// 不是用户切过去的：App 切换带来的重新聚焦、新建窗口、上一扇窗口关闭或最小化。
    private func isPassive(_ sample: WindowFocusSample) -> Bool {
        if !sample.isKnownWindow || sample.previousWindowGone { return true }
        guard let activated = activatedAt[sample.pid] else { return false }
        return abs(sample.date.timeIntervalSince(activated)) < Self.activationSettle
    }

    private mutating func consumeSwitcherNote(for sample: WindowFocusSample) -> Bool {
        guard let note = switcherNote else { return false }
        guard sample.date.timeIntervalSince(note.date) <= Self.switcherWindow else {
            switcherNote = nil
            return false
        }
        guard note.window == sample.window else { return false }
        switcherNote = nil
        return true
    }
}
