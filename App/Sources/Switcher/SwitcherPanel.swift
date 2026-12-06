import AppKit
import SwiftUI
import SwitcherCore

/// 非激活浮动面板（方案 2.7）：不抢前台 App 的激活状态，键盘操作全部由全局 `CGEventTap` 处理。
/// 出现在鼠标所在的屏幕中央。窗口本身完全透明，四周留透明边（见 PanelGeometry）。
@MainActor
final class SwitcherPanel: NSPanel {
    // MARK: key 窗口策略（集中在这一处，便于回退）
    //
    // 玻璃在非 key 窗口里会呈现非激活外观（更灰、更平），所以让面板成为 key 窗口。
    // `.nonactivatingPanel` 保证成为 key 时不激活本 App；松开 ⌘ 由 EventTap 与
    // ModifierWatcher 的本地监听 + 轮询共同检测。
    // 回退：把下面改成 false 即可——canBecomeKey、present 里的 makeKey、keyDown 吞键都只读它。
    static let becomesKeyWindow = true

    /// 收起前等玻璃 materialize 消失的时间，不短于 PanelMotion.presentationAnimation。
    static let dismissDelay: TimeInterval = 0.18

    private let model: SwitcherViewModel
    /// 界面引擎为 nsh 且加载成功时的宿主；为 nil 时用 SwiftUI 视图。
    private let nshHost: NshSwitcherHost?
    private var pendingOrderOut: DispatchWorkItem?

    /// 实际使用的界面实现（nsh 加载失败时退回 SwiftUI）。
    var engine: UIEngine { nshHost == nil ? .swiftUI : .nsh }

    init(model: SwitcherViewModel) {
        self.model = model
        let initialSize = CGSize(width: 400, height: 240)
        UIRuntimeStatus.nshRequested = Preferences.uiEngine == .nsh
        nshHost = Preferences.uiEngine == .nsh ? NshSwitcherHost.make(model: model, size: initialSize) : nil
        super.init(
            contentRect: NSRect(origin: .zero, size: initialSize),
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
        // 卡片支持鼠标悬停选中与点击切换（悬停防误触见 SwitcherController.pointerHovered）。
        acceptsMouseMovedEvents = true
        contentView = nshHost?.view ?? Self.swiftUIContent(model: model)
    }

    private static func swiftUIContent(model: SwitcherViewModel) -> NSView {
        let host = NSHostingView(rootView: SwitcherView(model: model))
        // 面板尺寸由 frame(itemCount:on:) 决定，不让 SwiftUI 反过来改窗口大小。
        host.sizingOptions = []
        return host
    }

    override var canBecomeKey: Bool { Self.becomesKeyWindow }
    override var canBecomeMain: Bool { false }

    /// 面板是 key 时，会话中按下的其他键会落到这里；吞掉，免得系统提示音或把字符打进别处。
    override func keyDown(with event: NSEvent) {
        if !Self.becomesKeyWindow { super.keyDown(with: event) }
    }

    func present(itemCount: Int) {
        cancelPendingOrderOut()
        let visible = Self.screenUnderMouse().visibleFrame
        model.setAvailableScreenSize(
            PanelGeometry.Size(width: Double(visible.width), height: Double(visible.height))
        )
        setFrame(Self.frame(itemCount: itemCount, on: visible), display: true)
        orderFrontRegardless()
        if Self.becomesKeyWindow && !isKeyWindow { makeKey() }
    }

    /// 内容先在 SwiftUI 里做消失动画，`delay` 之后再收起窗口。期间再次 present 会取消收起。
    func dismiss(after delay: TimeInterval) {
        cancelPendingOrderOut()
        let work = DispatchWorkItem { [weak self] in self?.orderOut(nil) }
        pendingOrderOut = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelPendingOrderOut() {
        pendingOrderOut?.cancel()
        pendingOrderOut = nil
    }

    static func frame(itemCount: Int, on visible: NSRect) -> NSRect {
        let layout = PanelGeometry.layout(
            itemCount: itemCount,
            availableWidth: Double(visible.width),
            availableHeight: Double(visible.height),
            metrics: SwitcherMetrics.geometry
        )
        let width = CGFloat(layout.windowSize.width)
        let height = CGFloat(layout.windowSize.height)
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
