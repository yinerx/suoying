import AppKit
import SwiftUI

/// 承载 OnboardingView 的普通窗口。菜单栏 App 没有 Dock 图标，打开时要主动激活自己。
///
/// 标题栏透明、隐藏标题、内容铺满全尺寸：宣纸底色无缝贯通标题栏，没有顶部拼缝。
/// 权限轮询只在窗口可见时进行（打开时 start、关闭时 stop）。
@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let monitor = PermissionMonitor()

    var onAccessibilityChanged: ((Bool) -> Void)? {
        get { monitor.onAccessibilityChanged }
        set { monitor.onAccessibilityChanged = newValue }
    }

    func show() {
        if window == nil { window = makeWindow() }
        monitor.start()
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
    }

    private func makeWindow() -> NSWindow {
        let view = OnboardingView(monitor: monitor) { [weak self] in self?.close() }
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        // 标题仍然设置：隐藏后不显示，但「窗口」菜单与辅助功能仍会读到它。
        window.title = L10n.onboardingWindowTitle
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        return window
    }
}
