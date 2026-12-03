import AppKit
import Carbon.HIToolbox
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
    private var candidates: [WindowCandidate] = []
    private var revealWork: DispatchWorkItem?
    private var sessionHotkeys: [UInt32] = []
    private var sameAppHotkeys: [UInt32] = []
    /// 本次会话已请求过缩略图的窗口，列表刷新后不重复抓。
    private var requestedThumbnails = Set<UInt32>()
    /// 鼠标悬停防误触：面板出现时记下指针位置，指针真的动过才允许悬停改写选中项。
    private var hoverGate = PointerHoverGate()
    /// 正在处理一次悬停：期间产生的选中项变化不让网格自动滚动。
    private var isHandlingHover = false
    private(set) var hotkeysFailed = false
    /// 没有辅助功能权限时按下热键：交给 AppDelegate 弹出引导。
    var onMissingAccessibility: (() -> Void)?

    init(store: WindowStore) {
        self.store = store
        self.focus = FocusService(thread: store.axThread)
        model.onPointerHover = { [weak self] index in self?.pointerHovered(index) }
        model.onPointerClick = { [weak self] index in self?.pointerClicked(index) }
    }

    // MARK: - 常驻热键

    func installHotkeys() {
        let tab = UInt32(kVK_Tab)
        let ids = [
            hotkeys.register(.init(keyCode: tab, modifiers: HotkeyCenter.Combo.option)) { [weak self] in
                self?.trigger(.forward, scope: .allApps)
            },
            hotkeys.register(.init(keyCode: tab, modifiers: HotkeyCenter.Combo.optionShift)) { [weak self] in
                self?.trigger(.backward, scope: .allApps)
            }
        ]
        hotkeysFailed = ids.contains(nil)
        setSameAppHotkey(enabled: Preferences.sameAppHotkeyEnabled)
    }

    /// ⌥` / ⌥⇧`：只切换前台应用的窗口。
    func setSameAppHotkey(enabled: Bool) {
        sameAppHotkeys.forEach(hotkeys.unregister)
        sameAppHotkeys = []
        guard enabled else { return }
        let grave = UInt32(kVK_ANSI_Grave)
        sameAppHotkeys = [
            hotkeys.register(.init(keyCode: grave, modifiers: HotkeyCenter.Combo.option)) { [weak self] in
                self?.trigger(.forward, scope: .frontApp)
            },
            hotkeys.register(.init(keyCode: grave, modifiers: HotkeyCenter.Combo.optionShift)) { [weak self] in
                self?.trigger(.backward, scope: .frontApp)
            }
        ].compactMap { $0 }
    }

    // MARK: - 事件入口

    private func trigger(_ direction: MoveDirection, scope: SwitcherScope) {
        if !state.isActive {
            guard PermissionCenter.hasAccessibility else {
                onMissingAccessibility?()
                return
            }
            beginSession(scope: scope)
        }
        send(.trigger(
            direction: direction, itemCount: candidates.count,
            modifierHeld: ModifierWatcher.isOptionHeld
        ))
    }

    private func send(_ event: SwitcherEvent) {
        if state.phase == .visible, Self.isKeyboardNavigation(event) {
            hoverGate.reset(at: Self.pointerLocation())
        }
        let effects = SwitcherStateMachine.reduce(&state, event)
        effects.forEach(perform)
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
        registerSessionHotkeys()
        modifiers.start { [weak self] in self?.send(.modifierReleased) }
        // 缓存可能旧了：后台重新枚举一次，回来后保持选中同一扇窗口。
        store.refresh(options: options) { [weak self] fresh in self?.replace(with: fresh) }
    }

    private func endSession() {
        revealWork?.cancel()
        revealWork = nil
        modifiers.stop()
        sessionHotkeys.forEach(hotkeys.unregister)
        sessionHotkeys = []
        hoverGate.disarm()
        model.setPresented(false)
        panel.dismiss(after: SwitcherPanel.dismissDelay)
    }

    /// 先把透明窗口摆上来，下一轮 run loop 再让内容（玻璃）出现，走 materialize 过渡。
    private func showPanel() {
        hoverGate.reset(at: Self.pointerLocation())
        panel.present(itemCount: model.items.count)
        DispatchQueue.main.async { [weak self] in
            // 这期间会话可能已经结束（松开 ⌥），那就不再显示。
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
        guard let element = store.element(for: chosen.identity) else { return }
        focus.focus(window: element, pid: chosen.pid)
        store.noteFocused(chosen.identity)
    }

    private func filterOptions(scope: SwitcherScope) -> FilterOptions {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        return FilterOptions(
            ownPID: ProcessInfo.processInfo.processIdentifier,
            includeMinimized: Preferences.includeMinimized,
            includeHiddenApps: Preferences.includeHiddenApps,
            restrictToPID: scope == .frontApp ? front : nil
        )
    }

    // MARK: - 列表与缩略图

    private func apply(_ list: [WindowCandidate]) {
        candidates = list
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

    // MARK: - 会话期间的临时热键（被系统吞掉，不会传给前台 App）

    private func registerSessionHotkeys() {
        let bindings: [(Int, SwitcherEvent)] = [
            (kVK_LeftArrow, .move(.backward)),
            (kVK_RightArrow, .move(.forward)),
            (kVK_Escape, .cancel),
            (kVK_Return, .confirm),
            (kVK_ANSI_KeypadEnter, .confirm)
        ]
        for (key, event) in bindings {
            registerSessionKey(key) { [weak self] in self?.send(event) }
        }
        registerSessionKey(kVK_UpArrow) { [weak self] in self?.moveRow(.backward) }
        registerSessionKey(kVK_DownArrow) { [weak self] in self?.moveRow(.forward) }
    }

    private func registerSessionKey(_ keyCode: Int, handler: @escaping HotkeyCenter.Handler) {
        let modifierSets = [HotkeyCenter.Combo.option, HotkeyCenter.Combo.optionShift]
        for mods in modifierSets {
            let combo = HotkeyCenter.Combo(keyCode: UInt32(keyCode), modifiers: mods)
            if let id = hotkeys.register(combo, handler: handler) {
                sessionHotkeys.append(id)
            }
        }
    }

    private func moveRow(_ direction: MoveDirection) {
        let columns = model.layout(using: SwitcherMetrics.geometry).columns
        send(.moveRow(direction, columns: max(columns, 1)))
    }
}
