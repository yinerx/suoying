import AppKit
import Combine
import OSLog
import SwitcherCore

/// 切换面板的 nsh 宿主：把 `SwitcherViewModel` 翻译成 `SwitcherUIState`，推给 TSX 界面（`ui/`），
/// 再把界面的悬停 / 点击交回视图模型（与 SwiftUI 版走同一条路，防误触仍在 SwitcherController 里）。
///
/// - 视图模型的任何变化在同一轮 run loop 里合并成一条 `state` 事件；
/// - 界面画完一版后 post `frame { seq }`，这里记录「推送 → 画出」的延迟（Console：category `nsh`）；
/// - Debug 构建监视开发目录，`tools/install-ui-dev.sh` 写入后自动重新加载界面；
/// - 单独安装的签名界面包：画出首帧才记下 build（防回滚），超时不出首帧就换回上一版；
///   装好新包后（`.suoyingUIPackageInstalled`）等面板收起再热重载，不打断正在进行的切换。
@MainActor
final class NshSwitcherHost {
    let view: NSView

    private let surface: NshSurface
    private let model: SwitcherViewModel
    private let images: UIImageStore
    private let log = Logger(subsystem: "io.github.yinerx.suoying", category: "nsh")
    private var observation: AnyCancellable?
    private var flushScheduled = false
    private var seq = 0
    private var sentAt: [Int: CFAbsoluteTime] = [:]
    private var presentedSeq: Int?
    private var lastPresented = false
    private var devWatcher: DevelopmentWatcher?
    private var installObserver: NSObjectProtocol?
    private var reloadPending = false
    /// 刚加载、还没确认健康的签名包：加载时的 seq，以及超时检查。
    private var packageProbe: (afterSeq: Int, timeout: DispatchWorkItem)?
    private(set) var source: UISource?

    /// 新加载的签名包要在这段时间内画出首帧，否则换回上一版。
    private static let packageHealthTimeout: TimeInterval = 10

    #if DEBUG
    private static let isDebugBuild = true
    #else
    private static let isDebugBuild = false
    #endif

    /// 建不出界面或所有来源都加载失败时返回 nil，调用方退回 SwiftUI。
    static func make(model: SwitcherViewModel, size: CGSize) -> NshSwitcherHost? {
        let dataDirectory = UIPaths.dataDirectory
        try? FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        guard let surface = NshSurface(size: size, dataDirectory: dataDirectory) else {
            Logger(subsystem: "io.github.yinerx.suoying", category: "nsh").error("nsh surface could not be created")
            return nil
        }
        let host = NshSwitcherHost(surface: surface, model: model, dataDirectory: dataDirectory)
        guard host.loadFirstAvailable() else {
            surface.close()
            return nil
        }
        host.start()
        return host
    }

    private init(surface: NshSurface, model: SwitcherViewModel, dataDirectory: URL) {
        self.surface = surface
        self.model = model
        images = UIImageStore(dataDirectory: dataDirectory)
        view = surface.view
        surface.handle(SwitcherUIMessage.all)
        surface.onMessage = { [weak self] name, json in self?.receive(name, json: json) }
        images.onChange = { [weak self] in self?.scheduleFlush() }
    }

    private func start() {
        // objectWillChange 在值变化之前触发：下一轮 run loop 再读，拿到的是新值，且多次变化只推一次。
        observation = model.objectWillChange.sink { [weak self] _ in self?.scheduleFlush() }
        if Self.isDebugBuild {
            devWatcher = DevelopmentWatcher(directory: UIPaths.developmentDirectory) { [weak self] in
                self?.reloadFromDevelopment()
            }
        }
        installObserver = NotificationCenter.default.addObserver(
            forName: .suoyingUIPackageInstalled, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.requestReload() }
        }
        scheduleFlush()
    }

    /// 换上新界面包后重新挑来源加载；面板正显示时等它收起。
    func requestReload() {
        reloadPending = true
        if !model.isPresented { reloadNow() }
    }

    private func reloadNow() {
        reloadPending = false
        log.info("reloading nsh UI")
        if loadFirstAvailable() { scheduleFlush() }
    }

    // MARK: 加载

    @discardableResult
    private func loadFirstAvailable() -> Bool {
        let candidates = UISourcePolicy.candidates(
            isDebugBuild: Self.isDebugBuild,
            hasDevelopmentBundle: UIPaths.exists(UIPaths.developmentBundle),
            packageBuild: UIPackageStore.installed?.build,
            hasBundled: UIPaths.exists(UIPaths.bundledBundle),
            bundledBuild: UIPackageStore.bundled?.build
        )
        cancelPackageProbe()
        try? surface.setParams(json: Self.launchParams)
        for candidate in candidates where load(candidate) {
            source = candidate
            return true
        }
        let tried = candidates.map(\.rawValue).joined(separator: ", ")
        log.error("no nsh UI source could be loaded (tried: \(tried, privacy: .public))")
        return false
    }

    private func load(_ candidate: UISource) -> Bool {
        do {
            try perform(candidate)
            log.info("nsh UI loaded from \(candidate.rawValue, privacy: .public)")
            return true
        } catch {
            log.error("nsh UI \(candidate.rawValue, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            // 签名包加载失败：换回上一版再试一次（上一版的 build 没被顶掉，仍能通过校验）。
            if candidate == .package, UIPackageStore.rollback() { return load(candidate) }
            return false
        }
    }

    private func perform(_ candidate: UISource) throws {
        switch candidate {
        case .development:
            try surface.loadDevelopment(bundleJS: UIPaths.developmentBundle)
        case .package:
            let info = try surface.loadPackage(
                at: UIPaths.installedPackage,
                rootPublicKey: UIPaths.rootPublicKey ?? "",
                trustDirectory: UIPaths.trustDirectory,
                assetsRoot: UIPaths.packageAssets
            )
            log.info("nsh UI package \(info, privacy: .public)")
            startPackageProbe()
        case .bundled:
            guard let bundle = UIPaths.bundledBundle else { throw NshSurface.BridgeError(message: "no bundled UI") }
            try surface.loadBundled(bundle: bundle)
        }
    }

    // MARK: 签名包健康检查

    private func startPackageProbe() {
        let timeout = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.packageProbeTimedOut() }
        }
        packageProbe = (afterSeq: seq, timeout: timeout)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.packageHealthTimeout, execute: timeout)
    }

    private func cancelPackageProbe() {
        packageProbe?.timeout.cancel()
        packageProbe = nil
    }

    /// 新包画出了加载之后推的状态：确认健康，记下 build。
    private func confirmPackageIfProbing(drawn: Int) {
        guard let probe = packageProbe, drawn > probe.afterSeq else { return }
        cancelPackageProbe()
        do {
            try surface.acceptPackage()
            log.info("nsh UI package accepted")
        } catch {
            log.error("accept UI package failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func packageProbeTimedOut() {
        guard packageProbe != nil else { return }
        packageProbe = nil
        log.error("nsh UI package drew no frame in \(Self.packageHealthTimeout)s, rolling back")
        UIPackageStore.rollback()
        reloadNow()
    }

    private func reloadFromDevelopment() {
        guard UIPaths.exists(UIPaths.developmentBundle) else { return }
        log.info("development UI changed, reloading")
        if load(.development) {
            source = .development
            scheduleFlush()
        }
    }

    private static var launchParams: String {
        #"{"route":"switcher","protocol":\#(SwitcherUIState.protocolVersion)}"#
    }

    // MARK: 推送状态

    private func scheduleFlush() {
        guard !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.flush() }
        }
    }

    private func flush() {
        flushScheduled = false
        if reloadPending && !model.isPresented {
            reloadNow()
        }
        storeImages()
        seq += 1
        let state = makeState()
        notePresentation(state.presented)
        do {
            let data = try JSONEncoder().encode(state)
            sentAt[seq] = CFAbsoluteTimeGetCurrent()
            try surface.send("state", json: String(decoding: data, as: UTF8.self))
        } catch {
            log.error("send state failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func notePresentation(_ presented: Bool) {
        if presented && !lastPresented { presentedSeq = seq }
        lastPresented = presented
    }

    private func storeImages() {
        for item in model.items {
            if let icon = item.icon { images.storeIcon(icon, for: item.id.pid) }
            if let windowID = item.windowID, let thumbnail = model.thumbnails[windowID] {
                images.storeThumbnail(thumbnail, for: windowID)
            }
        }
    }

    private func makeState() -> SwitcherUIState {
        let appearance = PanelAppearance.resolve(
            style: model.panelStyle,
            reduceTransparency: model.reduceTransparency,
            increaseContrast: model.increaseContrast,
            reduceMotion: model.reduceMotion
        )
        return SwitcherUIState(
            seq: seq,
            presented: model.isPresented,
            scope: model.scope,
            items: model.items.map(uiItem),
            selection: model.selection,
            scrollToSelection: model.scrollsToSelection,
            appearance: .init(appearance, dark: Self.isDark(view)),
            layout: model.layout(using: SwitcherMetrics.geometry),
            strings: .init(empty: L10n.switcherEmpty, scopeAll: L10n.switcherScopeAll, minimized: L10n.switcherMinimized)
        )
    }

    private func uiItem(_ item: SwitcherViewModel.Item) -> SwitcherUIState.Item {
        SwitcherUIState.Item(
            id: item.id.description,
            title: item.title,
            appName: item.appName,
            icon: images.iconPath(for: item.id.pid),
            thumbnail: item.windowID.flatMap(images.thumbnailPath(for:)),
            minimized: item.isMinimized
        )
    }

    private static func isDark(_ view: NSView) -> Bool {
        let appearance = view.window?.effectiveAppearance ?? NSApp.effectiveAppearance
        return appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    // MARK: 界面发回的消息

    private func receive(_ name: String, json: String) {
        switch name {
        case SwitcherUIMessage.hover:
            if let index = SwitcherUIMessage.index(fromJSON: json) { model.pointerHovered(index) }
        case SwitcherUIMessage.click:
            if let index = SwitcherUIMessage.index(fromJSON: json) { model.pointerClicked(index) }
        case SwitcherUIMessage.frame:
            if let drawn = SwitcherUIMessage.seq(fromJSON: json) {
                noteFrame(drawn)
                confirmPackageIfProbing(drawn: drawn)
            }
        case SwitcherUIMessage.ready:
            log.info("nsh UI ready: \(json, privacy: .public)")
            scheduleFlush()
        default:
            log.debug("unhandled nsh message \(name, privacy: .public)")
        }
    }

    /// 记录推送到画出的延迟；面板刚出现的那一版单独标出，便于对比 SwiftUI 版的首帧。
    private func noteFrame(_ drawn: Int) {
        guard let sent = sentAt[drawn] else { return }
        let ms = (CFAbsoluteTimeGetCurrent() - sent) * 1000
        let kind = drawn == presentedSeq ? "present" : "update"
        log.info("nsh frame seq=\(drawn) \(kind, privacy: .public) \(ms, format: .fixed(precision: 1)) ms")
        sentAt = sentAt.filter { $0.key > drawn }
    }
}

extension Notification.Name {
    /// `UIPackageUpdater` 换上了新的签名界面包。
    static let suoyingUIPackageInstalled = Notification.Name("io.github.yinerx.suoying.uiPackageInstalled")
}

/// Debug 构建：监视开发目录，有写入就（去抖后）回调。目录不存在时先建出来。
@MainActor
private final class DevelopmentWatcher {
    private let source: DispatchSourceFileSystemObject
    private var pending: DispatchWorkItem?

    init?(directory: URL, onChange: @escaping @MainActor () -> Void) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fd = open(directory.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.debounce(onChange) }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
    }

    deinit {
        source.cancel()
    }

    private func debounce(_ onChange: @escaping @MainActor () -> Void) {
        pending?.cancel()
        let work = DispatchWorkItem { MainActor.assumeIsolated { onChange() } }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }
}
