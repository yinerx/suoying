import AppKit
import Combine
import SwitcherCore

/// 面板显示的数据。由 SwitcherController 写入，SwiftUI 读。
@MainActor
final class SwitcherViewModel: ObservableObject {
    struct Item: Identifiable, Equatable {
        let id: WindowIdentity
        let title: String
        let appName: String
        let icon: NSImage?
        let windowID: UInt32?
        let isMinimized: Bool
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var selection: Int?
    @Published private(set) var thumbnails: [UInt32: NSImage] = [:]
    @Published private(set) var panelStyle = PanelStyle.defaultStyle
    /// 从 NSWorkspace 读的无障碍设置。SwiftUI 环境值之外再兜一层，
    /// 两边任一为真就算开启（见 SwitcherView.appearance）。
    @Published private(set) var reduceTransparency = false
    @Published private(set) var increaseContrast = false
    @Published private(set) var reduceMotion = false
    /// 面板内容是否在场。窗口先 orderFront 再置 true，玻璃才有 materialize 出现的过程；
    /// 收起时先置 false，等消失动画结束再 orderOut（见 SwitcherPanel.dismiss(after:)）。
    @Published private(set) var isPresented = false
    /// 当前目标屏幕可见区域的宽高，供 SwiftUI 与 SwitcherPanel 共用同一份换行布局计算。
    @Published private(set) var availableScreenSize = PanelGeometry.Size(width: 1440, height: 900)
    /// 本次会话的范围（全部窗口 / 同应用 ⌥`），朱批聚焦栏第二行据此显示模式说明。
    @Published private(set) var scope = SwitcherScope.allApps

    /// 鼠标交互回调，由 SwitcherController 接到状态机（悬停防误触也在控制器里把关）。
    var onPointerHover: ((Int) -> Void)?
    var onPointerClick: ((Int) -> Void)?

    /// 最近一次选中项变化是否需要滚动到可见（在发布 `selection` 之前写入）。
    private(set) var scrollsToSelection = true

    private var iconCache: [pid_t: NSImage] = [:]

    func setItems(_ candidates: [WindowCandidate]) {
        items = candidates.map(item)
    }

    /// - Parameter scrollsIntoView: 键盘挑选时网格滚动到选中行；鼠标悬停改写选中项时传 `false`，
    ///   免得内容在指针下面滑走、又触发下一次悬停。
    func select(_ index: Int?, scrollsIntoView: Bool = true) {
        scrollsToSelection = scrollsIntoView
        selection = index
    }

    func setScope(_ newScope: SwitcherScope) {
        guard scope != newScope else { return }
        scope = newScope
    }

    func pointerHovered(_ index: Int) {
        onPointerHover?(index)
    }

    func pointerClicked(_ index: Int) {
        onPointerClick?(index)
    }

    func setPresented(_ presented: Bool) {
        guard isPresented != presented else { return }
        isPresented = presented
    }

    func setAvailableScreenSize(_ size: PanelGeometry.Size) {
        guard availableScreenSize != size else { return }
        availableScreenSize = size
    }

    /// 供视图与控制器共用的实时布局结果，始终与当前窗口列表数量一致。
    func layout(using metrics: PanelGeometry.Metrics) -> PanelGeometry.Layout {
        PanelGeometry.layout(
            itemCount: items.count,
            availableWidth: availableScreenSize.width,
            availableHeight: availableScreenSize.height,
            metrics: metrics
        )
    }

    func setThumbnail(_ image: NSImage, for windowID: UInt32) {
        thumbnails[windowID] = image
    }

    /// 每次会话开始时调用：读菜单里的面板风格和系统无障碍设置。
    func refreshAppearance() {
        let workspace = NSWorkspace.shared
        panelStyle = Preferences.panelStyle
        reduceTransparency = workspace.accessibilityDisplayShouldReduceTransparency
        increaseContrast = workspace.accessibilityDisplayShouldIncreaseContrast
        reduceMotion = workspace.accessibilityDisplayShouldReduceMotion
    }

    func clear() {
        items = []
        selection = nil
        thumbnails = [:]
    }

    private func item(_ candidate: WindowCandidate) -> Item {
        Item(
            id: candidate.identity,
            title: candidate.displayTitle,
            appName: candidate.app.name,
            icon: icon(for: candidate.pid),
            windowID: candidate.server?.windowID,
            isMinimized: candidate.isMinimized
        )
    }

    private func icon(for pid: pid_t) -> NSImage? {
        if let cached = iconCache[pid] { return cached }
        let icon = NSRunningApplication(processIdentifier: pid)?.icon
        iconCache[pid] = icon
        return icon
    }
}
