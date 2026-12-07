import AppKit
import SwitcherCore

/// 把系统事件翻译成 `SwitcherEvent`，交给纯函数状态机，再执行返回的副作用。
/// 自身不做「该不该切换」的判断。
@MainActor
final class SwitcherController {
    /// 方案 2.7：按下后延迟约 100ms 再显示，快速点按不闪面板。
    static let revealDelay: TimeInterval = 0.1

    private let store: WindowStore
    private let focus: FocusService
    private let thumbnails = ThumbnailService()
    private let hotkeys = HotkeyCenter()
    private let modifiers = ModifierWatcher()
    private let model = SwitcherViewModel()
    private lazy var panel = SwitcherPanel(model: model)

    private var state = SwitcherState()
    private var activeGeneration: UInt64 = 0
    private var candidates: [WindowCandidate] = []
    private var revealWork: DispatchWorkItem?
    /// 本次会话已请求过缩略图的窗口，列表刷新后不重复抓。
    private var requestedThumbnails = Set<UInt32>()
    /// 鼠标悬停防误触：面板出现时记下指针位置，指针真的动过才允许悬停改写选中项。
    private var hoverGate = PointerHoverGate()
    /// 正在处理一次悬停：期间产生的选中项变化不让网格自动滚动。
    private var isHandlingHover = false
    /// 已有辅助功能权限、但 `CGEventTap` 仍未能建立时为 true（通常需要重启梭影）。
    private(set) var hotkeysFailed = false

    // 切换统计：会话开始时记下来源 App、最前窗口与触发方式，提交时交给记录器。
    private let recorder: StatsRecorder?
    private var sessionSource: AppRef?
    private var sessionFrontPID: pid_t?
    private var sessionFrontWindow: WindowIdentity?
    private var sessionTrigger = SwitchTrigger.commandTab
    private var pendingConfirm = SwitchConfirm.releaseModifier

    init(store: WindowStore, recorder: StatsRecorder? = nil) {
        self.store = store
        self.recorder = recorder
        self.focus = FocusService(thread: store.axThread)
        hotkeys.onAction = { [weak self] action, generation in
            self?.handleHotkeyAction(action, generation: generation)
        }
        model.onPointerHover = { [weak self] index in self?.pointerHovered(index) }
        model.onPointerClick = { [weak self] index in self?.pointerClicked(index) }
    }

    // MARK: - 全局热键

    /// 确保全局 `CGEventTap` 与当前辅助功能权限状态同步。
    /// 缺少辅助功能权限时不报「快捷键失败」，避免与「权限与引导…（待授权）」重复误导。
    @discardableResult
    func ensureHotkeysInstalled() -> Bool {
        guard PermissionCenter.hasAccessibility else {
            hotkeys.stop()
            hotkeysFailed = false
            return false
        }
        let started = hotkeys.start(sameAppHotkeyEnabled: Preferences.sameAppHotkeyEnabled)
        hotkeysFailed = !started
        return started
    }

    /// ⌘` / ⌘⇧`：只切换前台应用的窗口。
    func setSameAppHotkey(enabled: Bool) {
        hotkeys.setSameAppHotkey(enabled: enabled)
    }

    // MARK: - 事件入口

    private func handleHotkeyAction(_ action: KeyEventAction, generation: UInt64) {
        switch action {
        case let .trigger(direction, scope):
            trigger(direction, scope: scope, generation: generation)
        case let .move(direction):
            guard state.isActive, generation == activeGeneration else { return }
            send(.move(direction))
        case let .moveRow(direction):
            guard state.isActive, generation == activeGeneration else { return }
            moveRow(direction)
        case .confirm:
            guard state.isActive, generation == activeGeneration else { return }
            send(.confirm)
        case .cancel:
            guard state.isActive, generation == activeGeneration else { return }
            send(.cancel)
        case .modifierReleased:
            guard state.isActive, generation == activeGeneration else { return }
            send(.modifierReleased)
        }
    }

    private func trigger(_ direction: MoveDirection, scope: SwitcherScope, generation: UInt64) {
        if !state.isActive {
            // 会话编号从 1 起单调递增，已结束会话的残留 trigger 不能重新开会话。
            guard generation > activeGeneration else { return }
            activeGeneration = generation
            sessionTrigger = scope == .frontApp ? .commandBacktick : (direction == .backward ? .commandShiftTab : .commandTab)
            beginSession(scope: scope)
        } else if generation != activeGeneration {
            return
        }
        send(.trigger(
            direction: direction, itemCount: candidates.count,
            modifierHeld: ModifierWatcher.isCommandHeld
        ))
    }

    private func send(_ event: SwitcherEvent) {
        if state.phase == .visible, Self.isKeyboardNavigation(event) {
            hoverGate.reset(at: Self.pointerLocation())
        }
        pendingConfirm = Self.confirmKind(of: event)
        let effects = SwitcherStateMachine.reduce(&state, event)
        effects.forEach(perform)
    }

    /// 一次提交是怎么确认的：点击记鼠标，回车记回车，其余（松开 ⌘、快速点按）记松开。
    private static func confirmKind(of event: SwitcherEvent) -> SwitchConfirm {
        switch event {
        case .click: return .mouseClick
        case .confirm: return .enterKey
        default: return .releaseModifier
        }
    }

    private static func isKeyboardNavigation(_ event: SwitcherEvent) -> Bool {
        switch event {
        case .trigger, .move, .moveRow: return true
        default: return false
        }
    }

    private func perform(_ effect: SwitcherEffect) {
        switch effect {
        case .scheduleReveal: scheduleReveal()
        case .showPanel: showPanel()
        case let .select(index): model.select(index, scrollsIntoView: !isHandlingHover)
        case .dismiss: endSession()
        case let .commit(index): commit(index)
        }
    }

    // MARK: - 鼠标

    /// 悬停：只在面板可见、且指针确实移动过时才交给状态机，避免静止指针抢走键盘初始选中项。
    private func pointerHovered(_ index: Int) {
        guard state.phase == .visible, hoverGate.accepts(Self.pointerLocation()) else { return }
        isHandlingHover = true
        send(.hover(index))
        isHandlingHover = false
    }

    /// 点击是明确意图，不经过防误触闸门；面板可见时立即选中并切过去。
    private func pointerClicked(_ index: Int) {
        guard state.phase == .visible else { return }
        send(.click(index))
    }

    private static func pointerLocation() -> PointerLocation {
        let point = NSEvent.mouseLocation
        return PointerLocation(x: Double(point.x), y: Double(point.y))
    }

    // MARK: - 会话

    private func beginSession(scope: SwitcherScope) {
        let front = NSWorkspace.shared.frontmostApplication
        sessionFrontPID = front?.processIdentifier
        sessionSource = front.map {
            AppRef(bundleID: $0.bundleIdentifier ?? "pid.\($0.localizedName ?? "unknown")", name: $0.localizedName ?? "")
        }
        sessionFrontWindow = nil
        let options = filterOptions(scope: scope)
        let visible = SwitcherPanel.screenUnderMouse().visibleFrame
        requestedThumbnails = []
        hoverGate.disarm()
        model.setScope(scope)
        model.refreshAppearance()
        model.setAvailableScreenSize(
            PanelGeometry.Size(width: Double(visible.width), height: Double(visible.height))
        )
        apply(store.cachedList(options: options))
        modifiers.start { [weak self] in self?.send(.modifierReleased) }
        // 缓存可能旧了：后台重新枚举一次，回来后保持选中同一扇窗口。
        store.refresh(options: options) { [weak self] fresh in self?.replace(with: fresh) }
    }

    private func endSession() {
        revealWork?.cancel()
        revealWork = nil
        modifiers.stop()
        hotkeys.endSession(generation: activeGeneration)
        hoverGate.disarm()
        model.setPresented(false)
        panel.dismiss(after: SwitcherPanel.dismissDelay)
    }

    /// 先把透明窗口摆上来，下一轮 run loop 再让内容（玻璃）出现，走 materialize 过渡。
    private func showPanel() {
        hoverGate.reset(at: Self.pointerLocation())
        panel.present(itemCount: model.items.count)
        DispatchQueue.main.async { [weak self] in
            // 这期间会话可能已经结束（松开 ⌘），那就不再显示。
            guard let self, self.state.phase == .visible else { return }
            self.model.setPresented(true)
        }
    }

    private func scheduleReveal() {
        let work = DispatchWorkItem { [weak self] in self?.send(.revealDeadline) }
        revealWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.revealDelay, execute: work)
    }

    private func commit(_ index: Int) {
        guard candidates.indices.contains(index) else { return }
        let chosen = candidates[index]
        if let element = store.element(for: chosen.identity) {
            focus.focus(window: element, pid: chosen.pid)
        } else {
            // 其他 Space 上、没有 AX 元素的全屏窗口：激活应用，系统会切到它的 Space。
            focus.activate(pid: chosen.pid)
        }
        store.noteFocused(chosen.identity)
        recordSwitch(to: chosen)
    }

    /// 交给统计记录器。选中的就是会话开始时最前的那扇窗口时不计（切了等于没切）。
    private func recordSwitch(to chosen: WindowCandidate) {
        guard let recorder else { return }
        let target = AppRef(bundleID: chosen.app.bundleID ?? "pid.\(chosen.app.name)", name: chosen.app.name)
        let record = SwitchRecord(
            date: Date(), target: target, source: sessionSource,
            trigger: sessionTrigger, confirm: pendingConfirm
        )
        recorder.record(record, chosenIsFrontWindow: chosen.identity == sessionFrontWindow)
    }

    private func filterOptions(scope: SwitcherScope) -> FilterOptions {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        return FilterOptions(
            ownPID: ProcessInfo.processInfo.processIdentifier,
            includeMinimized: Preferences.includeMinimized,
            includeHiddenApps: Preferences.includeHiddenApps,
            restrictToPID: scope == .frontApp ? front : nil,
            fullScreenFrames: WindowEnumerator.fullScreenFrames()
        )
    }

    // MARK: - 列表与缩略图

    private func apply(_ list: [WindowCandidate]) {
        candidates = list
        // 列表按最近使用排序：前台应用排最前的那扇窗口就是当前最前窗口。
        if sessionFrontWindow == nil, let pid = sessionFrontPID {
            sessionFrontWindow = list.first { $0.pid == pid }?.identity
        }
        model.setItems(list)
        loadThumbnails(for: list)
    }

    private func replace(with fresh: [WindowCandidate]) {
        guard state.isActive else { return }
        let selectedID = state.selection.flatMap { candidates.indices.contains($0) ? candidates[$0].identity : nil }
        let selection = SelectionNavigator.reconcile(
            selectedID: selectedID, previousIndex: state.selection, newIDs: fresh.map(\.identity)
        )
        apply(fresh)
        send(.itemsChanged(count: fresh.count, selection: selection))
        if state.phase == .visible { panel.present(itemCount: fresh.count) }
    }

    private func loadThumbnails(for list: [WindowCandidate]) {
        let ids = list.compactMap { $0.server?.windowID }.filter { !requestedThumbnails.contains($0) }
        requestedThumbnails.formUnion(ids)
        for id in ids {
            if let cached = thumbnails.cachedImage(for: id) { model.setThumbnail(cached, for: id) }
        }
        thumbnails.refresh(windowIDs: ids) { [weak self] id, image in
            self?.model.setThumbnail(image, for: id)
        }
    }

    private func moveRow(_ direction: MoveDirection) {
        let columns = model.layout(using: SwitcherMetrics.geometry).columns
        send(.moveRow(direction, columns: max(columns, 1)))
    }
}
