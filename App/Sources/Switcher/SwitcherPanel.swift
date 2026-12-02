import AppKit
import SwiftUI

/// 非激活浮动面板（方案 2.7）：不抢前台 App 的激活状态，也不成为 key window，
/// 键盘输入全部由 Carbon 热键处理。出现在鼠标所在的屏幕中央。
@MainActor
final class SwitcherPanel: NSPanel {
    private let hosting: NSHostingView<SwitcherView>

    init(model: SwitcherViewModel) {
        let host = NSHostingView(rootView: SwitcherView(model: model))
        // 面板尺寸由 frame(itemCount:on:) 决定，不让 SwiftUI 反过来改窗口大小。
        host.sizingOptions = []
        hosting = host
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 240),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        contentView = hosting
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func present(itemCount: Int) {
        let screen = Self.screenUnderMouse()
        setFrame(Self.frame(itemCount: itemCount, on: screen.visibleFrame), display: true)
        orderFrontRegardless()
    }

    func dismiss() {
        orderOut(nil)
    }

    static func frame(itemCount: Int, on visible: NSRect) -> NSRect {
        let cards = CGFloat(max(itemCount, 1))
        let stripWidth = cards * SwitcherMetrics.cardWidth + (cards - 1) * SwitcherMetrics.spacing
        let wanted = itemCount == 0 ? 380 : stripWidth + SwitcherMetrics.panelPadding * 2
        let width = min(wanted, visible.width - 80)
        let height = itemCount == 0 ? 160 : SwitcherMetrics.cardHeight + SwitcherMetrics.chromeHeight
        return NSRect(
            x: visible.midX - width / 2,
            y: visible.midY - height / 2,
            width: width,
            height: height
        ).integral
    }

    static func screenUnderMouse() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens[0]
    }
}
