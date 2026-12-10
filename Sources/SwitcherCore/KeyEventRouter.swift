/// 全局键盘事件路由（纯逻辑，无平台依赖）：决定某次键盘事件是「吞掉并触发动作」「仅吞掉」还是「放行」。
///
/// 平台层（`CGEventTap` 后台线程）只负责把 `CGEvent` 翻译成键码与修饰键位，交给 `KeyEventRouter` 裁决，
/// 保证在活跃会话中所有未绑定的 `⌘ + 键`（如 `⌘Q` / `⌘W` / `⌘H`）都会被吞掉，不会穿透给前台 App。
public enum KeyCode {
    public static let returnKey: UInt16 = 0x24
    public static let tab: UInt16 = 0x30
    public static let grave: UInt16 = 0x32
    public static let escape: UInt16 = 0x35
    public static let keypadEnter: UInt16 = 0x4C
    public static let leftArrow: UInt16 = 0x7B
    public static let rightArrow: UInt16 = 0x7C
    public static let downArrow: UInt16 = 0x7D
    public static let upArrow: UInt16 = 0x7E
}

/// 只关心参与快捷键匹配的四种修饰键；忽略 CapsLock / Fn 等，避免开着大写锁定时 `⌘Tab` 失效。
public struct KeyModifiers: OptionSet, Equatable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let command = KeyModifiers(rawValue: 1 << 0)
    public static let shift = KeyModifiers(rawValue: 1 << 1)
    public static let option = KeyModifiers(rawValue: 1 << 2)
    public static let control = KeyModifiers(rawValue: 1 << 3)
}

/// `KeyEventRouter` 产出的高层动作，由平台层异步派发给主线程的 `SwitcherController`。
public enum KeyEventAction: Equatable, Sendable {
    case trigger(direction: MoveDirection, scope: SwitcherScope)
    case move(MoveDirection)
    case moveRow(MoveDirection)
    case confirm
    case cancel
    case modifierReleased

    /// 会话进行中可以直接交给状态机的动作。`trigger`（可能开新会话）与 `moveRow`（要先算列数）由平台层单独处理，返回 nil。
    public var sessionEvent: SwitcherEvent? {
        switch self {
        case let .move(direction): return .move(direction)
        case .confirm: return .confirm
        case .cancel: return .cancel
        case .modifierReleased: return .modifierReleased
        case .trigger, .moveRow: return nil
        }
    }
}

/// 单次系统键盘事件的裁决结果。
public struct KeyEventDecision: Equatable, Sendable {
    /// `true` 表示事件 tap 应返回 `nil` 吞掉该事件；`false` 表示放行给系统与前台 App。
    public let consume: Bool
    public let action: KeyEventAction?
    /// 产生动作所属的会话代数，用于避免旧会话在主线程延迟收尾时误清掉新会话的状态。
    public let sessionGeneration: UInt64

    public init(consume: Bool, action: KeyEventAction? = nil, sessionGeneration: UInt64 = 0) {
        self.consume = consume
        self.action = action
        self.sessionGeneration = sessionGeneration
    }
}

/// 维护 EventTap 侧的轻量会话状态与「已吞掉按键的 keyUp 配对」：
/// - 在 EventTap 线程同步维护 `isSessionActive`，消除「刚按 `⌘Tab`、主线程尚未就绪时立刻按 `⌘Q`」的竞态窗口；
/// - 记录已被吞掉 `keyDown` 的键码，确保对应的 `keyUp`（以及取消后的残留 autorepeat）也被吞掉，不会把孤立按键漏给前台 App。
public struct KeyEventRouter: Equatable, Sendable {
    public private(set) var isSessionActive = false
    public private(set) var sessionGeneration: UInt64 = 0
    public var sameAppHotkeyEnabled: Bool
    private var swallowedKeyCodes: Set<UInt16> = []

    public init(sameAppHotkeyEnabled: Bool = true) {
        self.sameAppHotkeyEnabled = sameAppHotkeyEnabled
    }

    /// 供主线程在非键盘路径结束会话时同步回退状态（如鼠标点击卡片、轮询发现 `⌘` 已松开）。
    /// 只有代数匹配当前会话时才生效，不会误伤紧随其后新开启的会话。
    public mutating func endSession(generation: UInt64) {
        guard isSessionActive, sessionGeneration == generation else { return }
        isSessionActive = false
    }

    /// 强制重置会话状态（如 EventTap 停止或重置时）。
    public mutating func reset() {
        isSessionActive = false
        swallowedKeyCodes.removeAll()
    }

    /// 处理 `keyDown`。
    public mutating func handleKeyDown(
        keyCode: UInt16, modifiers: KeyModifiers, isAutorepeat: Bool
    ) -> KeyEventDecision {
        if isSessionActive {
            return handleActiveKeyDown(keyCode: keyCode, modifiers: modifiers, isAutorepeat: isAutorepeat)
        }
        return handleIdleKeyDown(keyCode: keyCode, modifiers: modifiers, isAutorepeat: isAutorepeat)
    }

    /// 处理 `keyUp`：只吞掉之前已经吞过 `keyDown` 的按键，避免把孤立的 `keyUp` 漏给前台 App，
    /// 也不吞掉会话前已按下的普通键的 `keyUp`（防止前台 App 卡键）。
    public mutating func handleKeyUp(keyCode: UInt16) -> KeyEventDecision {
        guard swallowedKeyCodes.remove(keyCode) != nil else {
            return KeyEventDecision(consume: false)
        }
        return KeyEventDecision(consume: true)
    }

    /// 处理 `flagsChanged`：**永远不吞掉** `flagsChanged` 本身，以免破坏系统或前台 App 的修饰键状态。
    public mutating func handleFlagsChanged(modifiers: KeyModifiers) -> KeyEventDecision {
        guard isSessionActive, !modifiers.contains(.command) else {
            return KeyEventDecision(consume: false)
        }
        let gen = sessionGeneration
        isSessionActive = false
        return KeyEventDecision(consume: false, action: .modifierReleased, sessionGeneration: gen)
    }

    // MARK: - 内部裁决

    private mutating func handleIdleKeyDown(
        keyCode: UInt16, modifiers: KeyModifiers, isAutorepeat: Bool
    ) -> KeyEventDecision {
        // 如果某个键刚在上一轮会话中被吞掉（如按住 Tab 时按了 Esc 取消），剩余的 autorepeat 继续吞掉但不重新呼出。
        if isAutorepeat {
            return KeyEventDecision(consume: swallowedKeyCodes.contains(keyCode))
        }
        guard isPureCommand(modifiers), let scope = triggerScope(for: keyCode) else {
            // 新的物理按下且放行：清掉可能因丢 keyUp 残留的记录，避免误吞本次按键的 keyUp。
            swallowedKeyCodes.remove(keyCode)
            return KeyEventDecision(consume: false)
        }
        let direction: MoveDirection = modifiers.contains(.shift) ? .backward : .forward
        sessionGeneration &+= 1
        isSessionActive = true
        swallowedKeyCodes.insert(keyCode)
        return KeyEventDecision(
            consume: true,
            action: .trigger(direction: direction, scope: scope),
            sessionGeneration: sessionGeneration
        )
    }

    private mutating func handleActiveKeyDown(
        keyCode: UInt16, modifiers: KeyModifiers, isAutorepeat: Bool
    ) -> KeyEventDecision {
        // 会话中收到了不带 ⌘ 的按键：说明 ⌘ 实际已经松开、只是 flagsChanged 晚到或丢失。
        // 放行本次正常打字，并立刻结束会话。
        guard modifiers.contains(.command) else {
            let gen = sessionGeneration
            isSessionActive = false
            swallowedKeyCodes.remove(keyCode)
            return KeyEventDecision(consume: false, action: .modifierReleased, sessionGeneration: gen)
        }

        let gen = sessionGeneration
        swallowedKeyCodes.insert(keyCode)
        if let action = navigationAction(keyCode: keyCode, modifiers: modifiers) {
            return KeyEventDecision(consume: true, action: action, sessionGeneration: gen)
        }
        if let action = Self.endingAction(for: keyCode) {
            // 按住 Esc / 回车的自动连发：只吞掉，不重复结束会话。
            guard !isAutorepeat else { return KeyEventDecision(consume: true) }
            isSessionActive = false
            return KeyEventDecision(consume: true, action: action, sessionGeneration: gen)
        }
        // 会话期间所有其他 ⌘+键（如 ⌘Q / ⌘W / ⌘H / ⌘M 等）全部拦截吞掉，防止穿透误操作前台 App。
        return KeyEventDecision(consume: true)
    }

    /// 会话中的导航键：Tab / ⌘`（开着同应用开关时）继续触发，← → 在卡片间移动，↑ ↓ 换行。自动连发照常生效。
    private func navigationAction(keyCode: UInt16, modifiers: KeyModifiers) -> KeyEventAction? {
        if let scope = triggerScope(for: keyCode) {
            let direction: MoveDirection = modifiers.contains(.shift) ? .backward : .forward
            return .trigger(direction: direction, scope: scope)
        }
        switch keyCode {
        case KeyCode.leftArrow: return .move(.backward)
        case KeyCode.rightArrow: return .move(.forward)
        case KeyCode.upArrow: return .moveRow(.backward)
        case KeyCode.downArrow: return .moveRow(.forward)
        default: return nil
        }
    }

    /// 结束会话的键：Esc 取消，回车与小键盘回车确认。
    private static func endingAction(for keyCode: UInt16) -> KeyEventAction? {
        switch keyCode {
        case KeyCode.escape: return .cancel
        case KeyCode.returnKey, KeyCode.keypadEnter: return .confirm
        default: return nil
        }
    }

    /// 仅允许 ⌘ 或 ⌘⇧，排除同时按着 ⌃ / ⌥ 的组合（如 ⌃⌘Tab、⌥⌘Tab）。
    private func isPureCommand(_ modifiers: KeyModifiers) -> Bool {
        modifiers.contains(.command) && modifiers.isDisjoint(with: [.control, .option])
    }

    private func triggerScope(for keyCode: UInt16) -> SwitcherScope? {
        switch keyCode {
        case KeyCode.tab:
            return .allApps
        case KeyCode.grave where sameAppHotkeyEnabled:
            return .frontApp
        default:
            return nil
        }
    }
}
