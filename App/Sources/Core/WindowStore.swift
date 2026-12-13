import AppKit
import ApplicationServices
import SwitcherCore

/// 窗口缓存 + MRU 顺序。
///
/// 线程模型：
/// - `queue`（串行）持有全部可变状态，上面只做很快的操作，主线程可以 sync 读；
/// - `workQueue` 做耗时的 AX 枚举，完成后再到 `queue` 上落盘；
/// - AX 通知跑在 `axThread` 上，转交给 `queue`；
/// - 对外回调一律回到主线程。
final class WindowStore {
    private let ownPID: pid_t
    private let queue = DispatchQueue(label: "suoying.window-store", qos: .userInitiated)
    private let workQueue = DispatchQueue(label: "suoying.enumerate", qos: .userInitiated)
    let axThread: RunLoopThread
    private let hub: AXObserverHub

    // 以下只在 `queue` 上读写。
    private var raw = EnumerationResult()
    private var mru = MRUList<WindowIdentity>(capacity: 256)
    /// CG 窗口号 → 上次配对到的 AX 身份，以及那时的 AX 元素。
    /// 窗口进了别的 Space（全屏）后 AX 看不到它，靠这两份接上 MRU 和聚焦。
    private var memory = WindowIdentityMemory()
    private var rememberedElements: [WindowIdentity: AXUIElement] = [:]
    private var observedPIDs = Set<pid_t>()
    private var refreshScheduled = false
    /// 只在 `axThread` 上读写：每个 App 上一次的焦点窗口（判断它是否已关闭或最小化）。
    private var lastFocusedElement: [pid_t: AXUIElement] = [:]

    /// 焦点窗口变化的采样（切换统计判定同一个 App 内的窗口切换用），在主线程回调。`start()` 之前设置。
    var onFocusSample: ((WindowFocusSample) -> Void)?

    init(ownPID: pid_t = ProcessInfo.processInfo.processIdentifier) {
        self.ownPID = ownPID
        let thread = RunLoopThread(name: "suoying.ax")
        self.axThread = thread
        self.hub = AXObserverHub(thread: thread)
    }

    /// 主线程调用一次。
    func start() {
        axThread.startAndWait()
        hub.onEvent = { [weak self] event in self?.handle(event) }
        observeWorkspace()
        refresh(options: FilterOptions(ownPID: ownPID)) { _ in }
    }

    // MARK: - 查询

    /// 用缓存立刻构建列表（呼出时用，不等 AX）。主线程调用。
    func cachedList(options: FilterOptions) -> [WindowCandidate] {
        let apps = WindowEnumerator.runningApps()
        return queue.sync { build(apps: apps, options: options) }
    }

    /// 重新枚举，完成后在主线程回调。主线程调用。
    func refresh(options: FilterOptions, completion: @escaping ([WindowCandidate]) -> Void) {
        let apps = WindowEnumerator.runningApps()
        workQueue.async { [self] in
            let fresh = WindowEnumerator.enumerate(apps: apps, ownPID: ownPID)
            let list: [WindowCandidate] = queue.sync {
                raw = fresh
                observedPIDs = Set(fresh.observedPIDs)
                remember(fresh)
                pruneMRU(alivePIDs: Set(apps.map(\.pid)))
                return build(apps: apps, options: options)
            }
            syncObservers(pids: fresh.observedPIDs)
            DispatchQueue.main.async { completion(list) }
        }
    }

    func element(for identity: WindowIdentity) -> AXUIElement? {
        queue.sync { raw.elements[identity] ?? rememberedElements[identity] }
    }

    /// 我们自己聚焦了某扇窗口后立即记一笔，不必等 AX 通知。
    func noteFocused(_ identity: WindowIdentity) {
        queue.async { [self] in mru.touch(identity) }
    }

    // MARK: - 内部

    private func build(apps: [AppDescriptor], options: FilterOptions) -> [WindowCandidate] {
        WindowListBuilder.build(
            probes: raw.probes, apps: apps, servers: raw.servers, options: options, mru: mru,
            remembered: memory.identities
        )
    }

    private func remember(_ fresh: EnumerationResult) {
        // CGWindowList 偶发取不到时别把记忆清空。
        guard !fresh.servers.isEmpty else { return }
        let matches = WindowMatcher.match(probes: fresh.probes, servers: fresh.servers)
        memory.record(matches)
        memory.retain(aliveWindowIDs: Set(fresh.servers.map(\.windowID)))
        for identity in matches.keys {
            rememberedElements[identity] = fresh.elements[identity]
        }
        let alive = Set(memory.identities.values)
        rememberedElements = rememberedElements.filter { alive.contains($0.key) }
    }

    private func pruneMRU(alivePIDs: Set<pid_t>) {
        mru.retain(only: Set(mru.items.filter { alivePIDs.contains($0.pid) }))
    }

    private func syncObservers(pids: [pid_t]) {
        let alive = Set(pids)
        axThread.perform { [hub] in hub.sync(alive: alive) }
    }

    private func handle(_ event: AXObserverHub.Event) {
        switch event {
        case let .focusedWindowChanged(pid, window):
            let identity = AXClient.identity(of: window, pid: pid)
            queue.async { [self] in mru.touch(identity) }
            emitFocusSample(pid: pid, window: window, identity: identity)
        case .windowsChanged:
            scheduleBackgroundRefresh()
        }
    }

    /// 在 `axThread` 上采样：角色、是否已在窗口列表里、上一扇焦点窗口是否已关闭或最小化。只读这些属性，不读标题。
    private func emitFocusSample(pid: pid_t, window: AXUIElement, identity: WindowIdentity) {
        guard let onFocusSample else { return }
        let previous = lastFocusedElement[pid]
        lastFocusedElement[pid] = window
        let previousGone = previous.map { !CFEqual($0, window) && Self.isGoneOrMinimized($0) } ?? false
        let known = queue.sync { raw.elements[identity] != nil }
        let sample = WindowFocusSample(
            pid: pid, window: identity,
            role: AXClient.string(window, kAXRoleAttribute), subrole: AXClient.string(window, kAXSubroleAttribute),
            isKnownWindow: known, previousWindowGone: previousGone, date: Date()
        )
        DispatchQueue.main.async { onFocusSample(sample) }
    }

    /// 窗口已经关闭（AX 元素失效）或被最小化。
    private static func isGoneOrMinimized(_ window: AXUIElement) -> Bool {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(window, kAXRoleAttribute as CFString, &value)
        if status == .invalidUIElement { return true }
        return AXClient.bool(window, kAXMinimizedAttribute)
    }

    /// 合并 0.3 秒内的多次窗口变化，只刷新一次。
    private func scheduleBackgroundRefresh() {
        queue.async { [self] in
            guard !refreshScheduled else { return }
            refreshScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self else { return }
                self.queue.async { self.refreshScheduled = false }
                self.refresh(options: FilterOptions(ownPID: self.ownPID)) { _ in }
            }
        }
    }

    // MARK: - NSWorkspace

    private func observeWorkspace() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let pid = app.processIdentifier
            self.recordFocusedWindow(of: pid)
            // 菜单栏应用（.accessory）刚打开第一扇窗口时此前不在观察集合里，立刻排一次刷新以进入缓存。
            if pid != self.ownPID {
                let isObserved = self.queue.sync { self.observedPIDs.contains(pid) }
                if !isObserved { self.scheduleBackgroundRefresh() }
            }
        }
        let changes: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification
        ]
        for name in changes {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.scheduleBackgroundRefresh()
            }
        }
    }

    private func recordFocusedWindow(of pid: pid_t) {
        axThread.perform { [weak self] in
            let app = AXClient.application(pid)
            guard let window = AXClient.element(app, kAXFocusedWindowAttribute) else { return }
            self?.handle(.focusedWindowChanged(pid: pid, window: window))
        }
    }
}
