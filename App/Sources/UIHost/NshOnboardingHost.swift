import AppKit
import Combine
import OSLog
import SwitcherCore

/// 权限引导页的 nsh 宿主（`ui/` 的 `route: "onboarding"`）：把 `PermissionMonitor` 的状态推给界面，
/// 把界面的「请求授权 / 打开系统设置 / 重新启动 / 完成」交给 `PermissionCenter` 与窗口。
///
/// nsh 画不了 SF Symbols：App 图标与卡片上的符号由这里画成 PNG 写进 `${dataDir}/onboarding/`，按路径传给界面。
/// 深浅色切换时重画（符号颜色随外观变）。
@MainActor
final class NshOnboardingHost {
    let view: NSView
    /// 界面排好版后的内容高度：窗口据此调整高度。
    var onHeight: ((CGFloat) -> Void)?
    /// 「完成」。
    var onDone: (() -> Void)?

    private let surface: NshSurface
    private let monitor: PermissionMonitor
    private let images: OnboardingImages
    private let log = Logger(subsystem: "io.github.yinerx.suoying", category: "nsh")
    private var observation: AnyCancellable?
    private var appearanceObservation: NSKeyValueObservation?
    private var pushScheduled = false
    private var seq = 0
    /// 内容顶部让给透明标题栏的高度，由窗口告诉这里。
    var titlebarInset: CGFloat = 28 {
        didSet { schedulePush() }
    }

    /// 建不出界面或所有来源都加载失败时返回 nil，调用方退回 SwiftUI。
    static func make(monitor: PermissionMonitor, size: CGSize) -> NshOnboardingHost? {
        let dataDirectory = UIPaths.dataDirectory
        try? FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        guard let surface = NshSurface(size: size, dataDirectory: dataDirectory) else { return nil }
        let host = NshOnboardingHost(surface: surface, monitor: monitor, dataDirectory: dataDirectory)
        guard host.loadFirstAvailable() else {
            surface.close()
            return nil
        }
        host.start()
        return host
    }

    private init(surface: NshSurface, monitor: PermissionMonitor, dataDirectory: URL) {
        self.surface = surface
        self.monitor = monitor
        images = OnboardingImages(directory: dataDirectory.appendingPathComponent("onboarding", isDirectory: true))
        view = surface.view
        surface.handle(OnboardingUIMessage.all)
        surface.onMessage = { [weak self] name, json in self?.receive(name, json: json) }
    }

    private func loadFirstAvailable() -> Bool {
        try? surface.setParams(json: UISourceLoader.launchParams(route: OnboardingUIState.route))
        for candidate in UISourceLoader.candidates() {
            do {
                try UISourceLoader.load(candidate, into: surface)
                log.info("nsh onboarding loaded from \(candidate.rawValue, privacy: .public)")
                return true
            } catch {
                log.error("nsh onboarding \(candidate.rawValue, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        return false
    }

    private func start() {
        observation = monitor.objectWillChange.sink { [weak self] _ in self?.schedulePush() }
        appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.schedulePush() } }
        }
        schedulePush()
    }

    func close() {
        observation = nil
        appearanceObservation = nil
        surface.close()
    }

    // MARK: 推送状态

    private func schedulePush() {
        guard !pushScheduled else { return }
        pushScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.push() }
        }
    }

    private func push() {
        pushScheduled = false
        seq += 1
        let dark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let workspace = NSWorkspace.shared
        let state = OnboardingUIState(
            seq: seq,
            accessibility: monitor.accessibility,
            screenRecording: monitor.screenRecording,
            titlebarInset: titlebarInset,
            appearance: .init(
                dark: dark,
                increasedContrast: workspace.accessibilityDisplayShouldIncreaseContrast,
                reducedMotion: workspace.accessibilityDisplayShouldReduceMotion
            ),
            images: images.paths(dark: dark),
            strings: Self.strings
        )
        do {
            let data = try JSONEncoder().encode(state)
            try surface.send(OnboardingUIState.route, json: String(decoding: data, as: UTF8.self))
        } catch {
            log.error("send onboarding state failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static var strings: OnboardingUIState.Strings {
        OnboardingUIState.Strings(
            title: L10n.onboardingTitle,
            subtitle: L10n.onboardingSubtitle,
            accessibilityTitle: L10n.permAccessibilityTitle,
            accessibilityDetail: L10n.permAccessibilityDetail,
            screenTitle: L10n.permScreenTitle,
            screenDetail: L10n.permScreenDetail,
            granted: L10n.permGranted,
            pending: L10n.permPending,
            request: L10n.permRequest,
            openSettings: L10n.permOpenSettings,
            relaunchHint: L10n.onboardingRelaunchHint,
            relaunch: L10n.onboardingRelaunch,
            ready: L10n.onboardingReady,
            done: L10n.onboardingDone
        )
    }

    // MARK: 界面发回的消息

    private func receive(_ name: String, json: String) {
        switch name {
        case OnboardingUIMessage.ready:
            schedulePush()
        case OnboardingUIMessage.request:
            if let kind = OnboardingUIMessage.kind(fromJSON: json) { PermissionCenter.request(kind.center) }
        case OnboardingUIMessage.openSettings:
            if let kind = OnboardingUIMessage.kind(fromJSON: json) { PermissionCenter.openSettings(kind.center) }
        case OnboardingUIMessage.relaunch:
            PermissionCenter.relaunch()
        case OnboardingUIMessage.done:
            onDone?()
        case OnboardingUIMessage.layout:
            if let height = OnboardingUIMessage.height(fromJSON: json) { onHeight?(CGFloat(height)) }
        default:
            log.debug("unhandled onboarding message \(name, privacy: .public)")
        }
    }
}

private extension PermissionKind {
    var center: PermissionCenter.Kind {
        switch self {
        case .accessibility: return .accessibility
        case .screenRecording: return .screenRecording
        }
    }
}

/// 引导页的图片：App 图标与 SF Symbols 画成 PNG（2x）。深浅色各一套，画过就不再画。
@MainActor
private final class OnboardingImages {
    private struct Symbol {
        let key: String
        let name: String
        let pointSize: CGFloat
        let weight: NSFont.Weight
        let color: (_ dark: Bool) -> NSColor
    }

    private static let jade = NSColor(red: 0.24, green: 0.55, blue: 0.45, alpha: 1)
    private static let amber = NSColor(red: 0.74, green: 0.49, blue: 0.12, alpha: 1)
    private static let secondary: (Bool) -> NSColor = { dark in
        dark ? NSColor(white: 1, alpha: 0.55) : NSColor(white: 0, alpha: 0.5)
    }

    /// 与 OnboardingView.swift 用的符号、字号、颜色一致。
    private static let symbols = [
        Symbol(key: "accessibility", name: "accessibility", pointSize: 22, weight: .regular, color: secondary),
        Symbol(key: "screenRecording", name: "rectangle.dashed.badge.record", pointSize: 22, weight: .regular, color: secondary),
        Symbol(key: "granted", name: "checkmark.circle.fill", pointSize: 22, weight: .regular, color: { _ in jade }),
        Symbol(key: "ready", name: "checkmark.seal.fill", pointSize: 17, weight: .regular, color: { _ in jade }),
        Symbol(key: "grantedMark", name: "checkmark", pointSize: 9, weight: .bold, color: { _ in jade }),
        Symbol(key: "pendingMark", name: "hourglass", pointSize: 9, weight: .bold, color: { _ in amber }),
    ]

    private let directory: URL
    private var cache: [Bool: OnboardingUIState.Images] = [:]

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func paths(dark: Bool) -> OnboardingUIState.Images {
        if let cached = cache[dark] { return cached }
        var paths: [String: String] = [:]
        for symbol in Self.symbols {
            let url = directory.appendingPathComponent("\(symbol.key)-\(dark ? "dark" : "light").png")
            if write(Self.render(symbol, dark: dark), to: url) { paths[symbol.key] = url.path }
        }
        let iconURL = directory.appendingPathComponent("app-icon.png")
        let icon = write(Self.renderAppIcon(), to: iconURL) ? iconURL.path : nil
        let images = OnboardingUIState.Images(
            appIcon: icon, accessibility: paths["accessibility"], screenRecording: paths["screenRecording"],
            granted: paths["granted"], ready: paths["ready"],
            grantedMark: paths["grantedMark"], pendingMark: paths["pendingMark"]
        )
        cache[dark] = images
        return images
    }

    private func write(_ data: Data?, to url: URL) -> Bool {
        guard let data else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    private static func render(_ symbol: Symbol, dark: Bool) -> Data? {
        let config = NSImage.SymbolConfiguration(pointSize: symbol.pointSize, weight: symbol.weight)
            .applying(NSImage.SymbolConfiguration(paletteColors: [symbol.color(dark)]))
        guard let image = NSImage(systemSymbolName: symbol.name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return nil }
        return png(image, size: image.size)
    }

    /// 56pt 的 App 图标，按 2x 画成 112px。
    private static func renderAppIcon() -> Data? {
        png(NSApp.applicationIconImage, size: NSSize(width: 56, height: 56))
    }

    private static func png(_ image: NSImage, size: NSSize, scale: CGFloat = 2) -> Data? {
        let width = Int((size.width * scale).rounded(.up))
        let height = Int((size.height * scale).rounded(.up))
        guard width > 0, height > 0,
              let rep = NSBitmapImageRep(
                  bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                  bytesPerRow: 0, bitsPerPixel: 0
              ) else { return nil }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
