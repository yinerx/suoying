import AppKit
import SwiftUI

/// 承载 OnboardingView 的普通窗口。菜单栏 App 没有 Dock 图标，打开时要主动激活自己。
@MainActor
final class OnboardingWindowController {
    private var window: NSWindow?

    func show() {
        if window == nil { window = makeWindow() }
        window?.center()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func close() {
        window?.close()
    }

    private func makeWindow() -> NSWindow {
        let view = OnboardingView { [weak self] in self?.close() }
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = L10n.onboardingWindowTitle
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        return window
    }
}
