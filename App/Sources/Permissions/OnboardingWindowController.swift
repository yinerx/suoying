import AppKit
import SwiftUI

/// 承载 OnboardingView 的普通窗口。菜单栏 App 没有 Dock 图标，打开时要主动激活自己。
///
/// 标题栏透明、隐藏标题、内容铺满全尺寸：宣纸底色无缝贯通标题栏，没有顶部拼缝。
/// 权限轮询只在窗口可见时进行（打开时 start、关闭时 stop）。
///
/// 菜单里开着 nsh 界面时，内容换成 `NshOnboardingHost`（`ui/` 的 onboarding 页）；建不出来就退回 SwiftUI。
/// nsh 版的窗口宽 520、高度跟界面排版后报的内容高度走；回车等同「完成」（SwiftUI 版的默认按钮）。
@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private static let width: CGFloat = 520
    private var window: NSWindow?
    private let monitor = PermissionMonitor()
    private var nshHost: NshOnboardingHost?
    private var keyMonitor: Any?

    var onAccessibilityChanged: ((Bool) -> Void)? {
        get { monitor.onAccessibilityChanged }
        set { monitor.onAccessibilityChanged = newValue }
    }

    func show() {
        if window == nil { window = makeWindow() }
        monitor.start()
        installReturnKeyMonitor()
        window?.center()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        monitor.stop()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private func makeWindow() -> NSWindow {
        if Preferences.uiEngine == .nsh, let window = makeNshWindow() { return window }
        let view = OnboardingView(monitor: monitor) { [weak self] in self?.close() }
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        configure(window)
        return window
    }

    private func makeNshWindow() -> NSWindow? {
        let initial = NSSize(width: Self.width, height: 440)
        guard let host = NshOnboardingHost.make(monitor: monitor, size: initial) else { return nil }
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: initial),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        configure(window)
        host.view.frame = NSRect(origin: .zero, size: initial)
        window.contentView = host.view
        // fullSizeContentView：内容铺到标题栏下面，界面自己让出红绿灯那一条。
        host.titlebarInset = max(0, window.frame.height - window.contentLayoutRect.height)
        host.onDone = { [weak self] in self?.close() }
        host.onHeight = { [weak window] height in
            guard let window else { return }
            Self.resize(window, toContentHeight: height)
        }
        nshHost = host
        return window
    }

    /// 改内容高度时保持窗口顶边不动（标题栏不跳）。
    private static func resize(_ window: NSWindow, toContentHeight height: CGFloat) {
        let size = NSSize(width: width, height: height.rounded(.up))
        guard window.contentRect(forFrameRect: window.frame).size != size else { return }
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin.x = window.frame.minX
        frame.origin.y = window.frame.maxY - frame.height
        window.setFrame(frame, display: true, animate: false)
    }

    /// nsh 版没有 SwiftUI 的 `.keyboardShortcut(.defaultAction)`：引导窗是 key 窗口时，回车 = 完成。
    private func installReturnKeyMonitor() {
        guard nshHost != nil, keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // 本地监听本来就在主线程回调；先取出值类型再进主 actor。
            let isReturn = [36, 76].contains(event.keyCode)  // Return、小键盘 Enter
                && event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty
            let windowNumber = event.windowNumber
            let consumed = isReturn && MainActor.assumeIsolated { self?.confirmFromKeyboard(windowNumber) ?? false }
            return consumed ? nil : event
        }
    }

    private func confirmFromKeyboard(_ windowNumber: Int) -> Bool {
        guard let window, window.windowNumber == windowNumber, window.isKeyWindow else { return false }
        close()
        return true
    }

    private func configure(_ window: NSWindow) {
        // 标题仍然设置：隐藏后不显示，但「窗口」菜单与辅助功能仍会读到它。
        window.title = L10n.onboardingWindowTitle
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
    }
}
