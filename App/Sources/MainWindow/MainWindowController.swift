import AppKit
import SwiftUI

/// 主窗口：Arc 式布局，左侧高透玻璃侧栏，右侧独立圆角内容面板。
///
/// 打开时切到 `.regular`（Dock 出现图标、有应用菜单），关闭后切回 `.accessory`，进程继续在后台工作。
/// 窗口关闭后释放 SwiftUI 视图树，后台常驻的内存占用不变。
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model: MainModel
    private let context: MainContext

    init(model: MainModel, context: MainContext) {
        self.model = model
        self.context = context
        super.init()
    }

    var isVisible: Bool { window?.isVisible ?? false }

    func show(page: MainPage? = nil) {
        if let page { model.page = page }
        model.reload()
        let window = self.window ?? makeWindow()
        self.window = window
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // 下一轮再切策略：避免关窗动画被打断。
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.window?.contentView = nil
                self.window = nil
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.title = L10n.appName
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.minSize = NSSize(width: 960, height: 640)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setFrameAutosaveName("SuoyingMainWindow")
        window.tabbingMode = .disallowed
        let root = MainView(model: model, context: context)
        window.contentView = NSHostingView(rootView: root)
        if !window.setFrameUsingName("SuoyingMainWindow") { window.center() }
        return window
    }
}

/// 主窗口用到的 App 级动作（由 AppDelegate 提供）。
@MainActor
final class MainContext: ObservableObject {
    @Published var hotkeysFailed = false
    @Published var lastUpdateCheck = Preferences.lastUpdateCheck
    var checkForUpdates: () -> Void = {}
    var sameAppHotkeyChanged: (Bool) -> Void = { _ in }
    var permissionsChanged: () -> Void = {}
    let cli = CLIInstaller()
}
