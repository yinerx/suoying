import Foundation

/// 宿主（Swift）推给 nsh 界面（TSX，`ui/src/protocol.ts`）的切换面板状态：一条 `state` 事件的数据。
///
/// 界面只负责画：窗口列表、选中项、布局（行列拆法与尺寸，来自 `PanelGeometry`）、外观（来自
/// `PanelAppearance`）、文案（本地化在 Swift 侧）全部由宿主算好下发，所以尺寸与外观决策仍只有一个来源，
/// 并且都有单测。字段名是 JSON 协议的一部分，改动时同步改 `ui/src/protocol.ts` 并提升 `protocolVersion`。
public struct SwitcherUIState: Codable, Equatable, Sendable {
    /// 协议版本：界面发现版本比自己认识的新时，只画能画的部分。
    public static let protocolVersion = 1

    public struct Item: Codable, Equatable, Sendable {
        /// 稳定的窗口标识（同一窗口在多次推送间不变），界面用它做 key。
        public let id: String
        public let title: String
        public let appName: String
        /// 应用图标的本地文件路径（`${dataDir}` 下），没有为 nil。
        public let icon: String?
        /// 缩略图的本地文件路径（`${dataDir}` 下），尚未抓到或未授权屏幕录制为 nil。
        public let thumbnail: String?
        public let minimized: Bool

        public init(id: String, title: String, appName: String, icon: String?, thumbnail: String?, minimized: Bool) {
            self.id = id
            self.title = title
            self.appName = appName
            self.icon = icon
            self.thumbnail = thumbnail
            self.minimized = minimized
        }
    }

    /// `PanelAppearance` 的 JSON 形式，外加深浅色。
    public struct Appearance: Codable, Equatable, Sendable {
        /// `"glass"` 或 `"paper"`。
        public let surface: String
        public let dark: Bool
        public let selectionHalo: Bool
        public let increasedContrast: Bool
        public let prefersSolidFills: Bool
        public let reducedMotion: Bool
        public let unselectedOpacity: Double
        public let unselectedSaturation: Double
        public let minimizedSaturation: Double
        public let unselectedScale: Double
        public let selectedScale: Double
        public let selectedLift: Double
        public let selectedStrokeWidth: Double
        public let unselectedStrokeWidth: Double

        public init(_ appearance: PanelAppearance, dark: Bool) {
            surface = appearance.surface == .glass ? "glass" : "paper"
            self.dark = dark
            selectionHalo = appearance.selectionHalo
            increasedContrast = appearance.increasedContrast
            prefersSolidFills = appearance.prefersSolidFills
            reducedMotion = appearance.motion == .reduced
            unselectedOpacity = appearance.unselectedOpacity
            unselectedSaturation = appearance.unselectedSaturation
            minimizedSaturation = PanelAppearance.minimizedSaturation
            unselectedScale = appearance.unselectedScale
            selectedScale = appearance.selectedScale
            selectedLift = appearance.selectedLift
            selectedStrokeWidth = appearance.selectedStrokeWidth
            unselectedStrokeWidth = appearance.unselectedStrokeWidth
        }
    }

    /// `PanelGeometry.Layout` 的 JSON 形式（内容区坐标，不含窗口四周透明边）。
    public struct Layout: Codable, Equatable, Sendable {
        public struct Row: Codable, Equatable, Sendable {
            public let start: Int
            public let count: Int
            /// 该行相对内容区左边缘的起点（已居中）。
            public let leadingOffset: Double
        }

        public let columns: Int
        public let rows: [Row]
        public let contentWidth: Double
        public let contentHeight: Double
        public let gridViewportHeight: Double
        public let gridContentHeight: Double
        public let scrolls: Bool

        public init(_ layout: PanelGeometry.Layout) {
            columns = layout.columns
            rows = layout.rows.map {
                Row(start: $0.range.lowerBound, count: $0.range.count, leadingOffset: $0.leadingOffset)
            }
            contentWidth = layout.contentSize.width
            contentHeight = layout.contentSize.height
            gridViewportHeight = layout.gridViewportHeight
            gridContentHeight = layout.gridContentHeight
            scrolls = layout.scrollsVertically
        }
    }

    /// 会影响窗口尺寸的面板尺寸（`PanelDimensions`）。只在视图内部用的细节尺寸由界面自己定。
    public struct Dimensions: Codable, Equatable, Sendable {
        public let cardWidth: Double
        public let thumbHeight: Double
        public let titleGap: Double
        public let titleHeight: Double
        public let cardHeight: Double
        public let cardSpacing: Double
        public let rowSpacing: Double
        public let panelPadding: Double
        public let gridVerticalInset: Double
        public let topPadding: Double
        public let spotlightHeight: Double
        public let spotlightSpacing: Double
        public let bottomPadding: Double
        public let windowMargin: Double

        public static let current = Dimensions(
            cardWidth: PanelDimensions.cardWidth,
            thumbHeight: PanelDimensions.thumbHeight,
            titleGap: PanelDimensions.titleGap,
            titleHeight: PanelDimensions.titleHeight,
            cardHeight: PanelDimensions.cardHeight,
            cardSpacing: PanelDimensions.cardSpacing,
            rowSpacing: PanelDimensions.rowSpacing,
            panelPadding: PanelDimensions.panelPadding,
            gridVerticalInset: PanelDimensions.gridVerticalInset,
            topPadding: PanelDimensions.topPadding,
            spotlightHeight: PanelDimensions.spotlightHeight,
            spotlightSpacing: PanelDimensions.spotlightSpacing,
            bottomPadding: PanelDimensions.bottomPadding,
            windowMargin: PanelDimensions.windowMargin
        )
    }

    /// 本地化文案（Swift 的 L10n 提供）。
    public struct Strings: Codable, Equatable, Sendable {
        public let empty: String
        public let scopeAll: String
        public let minimized: String

        public init(empty: String, scopeAll: String, minimized: String) {
            self.empty = empty
            self.scopeAll = scopeAll
            self.minimized = minimized
        }
    }

    public let version: Int
    /// 递增序号：界面画完这一版后 post `frame { seq }`，宿主据此量首帧延迟。
    public let seq: Int
    /// 面板内容是否在场（出现 / 消失动画）。
    public let presented: Bool
    /// 聚焦栏第二行是否附带「当前桌面全部窗口」（同应用 ⌘` 模式只显示应用名）。
    public let showsScopeLabel: Bool
    public let items: [Item]
    public let selection: Int?
    /// 这次选中项变化是否要把选中行滚到可见（鼠标悬停改写的选中项不滚）。
    public let scrollToSelection: Bool
    public let appearance: Appearance
    public let layout: Layout
    public let dimensions: Dimensions
    public let strings: Strings

    public init(
        seq: Int,
        presented: Bool,
        scope: SwitcherScope,
        items: [Item],
        selection: Int?,
        scrollToSelection: Bool,
        appearance: Appearance,
        layout: PanelGeometry.Layout,
        strings: Strings
    ) {
        version = Self.protocolVersion
        self.seq = seq
        self.presented = presented
        showsScopeLabel = scope.showsScopeLabel
        self.items = items
        self.selection = Self.clampedSelection(selection, count: items.count)
        self.scrollToSelection = scrollToSelection
        self.appearance = appearance
        self.layout = Layout(layout)
        dimensions = .current
        self.strings = strings
    }

    /// 越界的选中项交给界面没有意义：空列表为 nil，其余夹到合法范围。
    static func clampedSelection(_ selection: Int?, count: Int) -> Int? {
        guard count > 0, let selection else { return nil }
        return min(max(selection, 0), count - 1)
    }
}

/// 界面发回宿主的消息名（TSX `host.post(name, data)`），与 `ui/nsh.json` 的 `capabilities.host` 一致。
public enum SwitcherUIMessage {
    /// 界面加载完成：`{ protocol, ui }`。
    public static let ready = "ready"
    /// 指针悬停到卡片：`{ index }`。
    public static let hover = "hover"
    /// 点击卡片：`{ index }`。
    public static let click = "click"
    /// 某一版状态已画出：`{ seq }`。
    public static let frame = "frame"

    public static let all = [ready, hover, click, frame]

    /// 从 `{ "index": n }` 里取下标；格式不对返回 nil。
    public static func index(fromJSON json: String) -> Int? {
        payload(json)?.index.flatMap(nonNegativeInteger)
    }

    /// 从 `{ "seq": n }` 里取序号；格式不对返回 nil。
    public static func seq(fromJSON json: String) -> Int? {
        payload(json)?.seq.flatMap(nonNegativeInteger)
    }

    /// 只认识需要的字段，其余忽略；`true` / 字符串等不是数字的值解码失败。
    private struct Payload: Decodable {
        let index: Double?
        let seq: Double?
    }

    private static func payload(_ json: String) -> Payload? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Payload.self, from: data)
    }

    private static func nonNegativeInteger(_ value: Double) -> Int? {
        guard value.rounded() == value, value >= 0, value < Double(Int32.max) else { return nil }
        return Int(value)
    }
}
