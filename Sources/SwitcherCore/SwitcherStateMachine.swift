/// 切换器的按键状态机：纯函数，输入事件，输出要执行的副作用。
/// 平台层（CGEventTap 热键、修饰键监听、计时器）只负责把系统事件翻译成 `SwitcherEvent`，
/// 再执行返回的 `SwitcherEffect`，自身不做判断。
public enum SwitcherPhase: Equatable, Sendable {
    /// 没有会话。
    case idle
    /// 已按下 ⌘Tab，但面板还没显示（等约 100ms，快速点按不闪面板）。
    case pending
    /// 面板已显示。
    case visible
}

public struct SwitcherState: Equatable, Sendable {
    public var phase: SwitcherPhase
    public var selection: Int?
    public var itemCount: Int

    public init(phase: SwitcherPhase = .idle, selection: Int? = nil, itemCount: Int = 0) {
        self.phase = phase
        self.selection = selection
        self.itemCount = itemCount
    }

    public var isActive: Bool { phase != .idle }

    /// 会话进行中且 `index` 落在当前列表范围内。
    func accepts(_ index: Int) -> Bool {
        isActive && index >= 0 && index < itemCount
    }
}

public enum SwitcherEvent: Equatable, Sendable {
    /// 热键触发（⌘Tab / ⌘⇧Tab / ⌘`）。`modifierHeld == false` 表示热键事件晚到、
    /// 修饰键其实已经松开了。
    case trigger(direction: MoveDirection, itemCount: Int, modifierHeld: Bool)
    /// 会话中的 Tab / ⇧Tab / ← / →。
    case move(MoveDirection)
    /// 多行网格中的 ↑ / ↓ 行间移动。
    case moveRow(MoveDirection, columns: Int)
    /// 显示延迟到期。
    case revealDeadline
    /// 会话中途窗口列表刷新了，`selection` 由 `SelectionNavigator.reconcile` 算好。
    case itemsChanged(count: Int, selection: Int?)
    /// 松开 ⌘。
    case modifierReleased
    /// 按 Enter。
    case confirm
    /// 按 Esc，或其他需要放弃的情况。
    case cancel
    /// 鼠标真实移动后悬停到第 n 张卡片上（防误触由平台层的 `PointerHoverGate` 把关）。
    case hover(Int)
    /// 鼠标点击第 n 张卡片：选中并立即切过去。
    case click(Int)
}

public enum SwitcherEffect: Equatable, Sendable {
    case scheduleReveal
    case showPanel
    case select(Int?)
    /// 收起面板（也会取消还没到期的显示计时器）。
    case dismiss
    /// 聚焦第 n 项。总是跟在 `.dismiss` 之后。
    case commit(Int)
}

public enum SwitcherStateMachine {
    public static func reduce(
        _ state: inout SwitcherState, _ event: SwitcherEvent
    ) -> [SwitcherEffect] {
        switch event {
        case let .trigger(direction, count, held):
            return trigger(&state, direction: direction, count: count, modifierHeld: held)
        case let .move(direction):
            return move(&state, direction: direction)
        case let .moveRow(direction, columns):
            return moveRow(&state, direction: direction, columns: columns)
        case .revealDeadline:
            return reveal(&state)
        case let .itemsChanged(count, selection):
            return itemsChanged(&state, count: count, selection: selection)
        case .modifierReleased, .confirm:
            return finish(&state)
        case .cancel:
            return cancel(&state)
        case let .hover(index):
            return hover(&state, index: index)
        case let .click(index):
            return click(&state, index: index)
        }
    }

    static func trigger(
        _ state: inout SwitcherState, direction: MoveDirection, count: Int, modifierHeld: Bool
    ) -> [SwitcherEffect] {
        if state.isActive { return move(&state, direction: direction) }
        state = SwitcherState(
            phase: .pending,
            selection: SelectionNavigator.initial(count: count, direction: direction),
            itemCount: count
        )
        guard modifierHeld else { return finish(&state) }
        return [.select(state.selection), .scheduleReveal]
    }

    static func move(_ state: inout SwitcherState, direction: MoveDirection) -> [SwitcherEffect] {
        guard state.isActive else { return [] }
        state.selection = SelectionNavigator.step(
            from: state.selection, count: state.itemCount, direction: direction
        )
        return [.select(state.selection)]
    }

    static func moveRow(
        _ state: inout SwitcherState, direction: MoveDirection, columns: Int
    ) -> [SwitcherEffect] {
        guard state.isActive else { return [] }
        state.selection = SelectionNavigator.stepRow(
            from: state.selection, count: state.itemCount, columns: columns, direction: direction
        )
        return [.select(state.selection)]
    }

    static func reveal(_ state: inout SwitcherState) -> [SwitcherEffect] {
        guard state.phase == .pending else { return [] }
        state.phase = .visible
        return [.showPanel]
    }

    static func itemsChanged(
        _ state: inout SwitcherState, count: Int, selection: Int?
    ) -> [SwitcherEffect] {
        guard state.isActive else { return [] }
        state.itemCount = count
        state.selection = count == 0 ? nil : selection.map { min(max($0, 0), count - 1) }
        return [.select(state.selection)]
    }

    static func finish(_ state: inout SwitcherState) -> [SwitcherEffect] {
        guard state.isActive else { return [] }
        let chosen = state.selection
        state = SwitcherState()
        guard let chosen else { return [.dismiss] }
        return [.dismiss, .commit(chosen)]
    }

    /// 悬停只改写选中项；越界、空闲或已经选中同一项时不发射任何副作用。
    static func hover(_ state: inout SwitcherState, index: Int) -> [SwitcherEffect] {
        guard state.accepts(index), state.selection != index else { return [] }
        state.selection = index
        return [.select(index)]
    }

    /// 点击 = 选中该项 + 立即结束会话并提交。
    static func click(_ state: inout SwitcherState, index: Int) -> [SwitcherEffect] {
        guard state.accepts(index) else { return [] }
        state.selection = index
        return finish(&state)
    }

    static func cancel(_ state: inout SwitcherState) -> [SwitcherEffect] {
        guard state.isActive else { return [] }
        state = SwitcherState()
        return [.dismiss]
    }
}
