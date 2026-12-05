// 生成 nsh 界面截图测试用的状态（tools/ui-snapshots.sh 调用）：
//   swift run suoying-ui-fixtures > ui/tests/.generated/states.json
//
// 布局（PanelGeometry）、外观（PanelAppearance）、尺寸（PanelDimensions）都由 SwitcherCore 现算，
// 与真机上宿主推给界面的数据同一来源。图片用占位符 `fixture:thumb/N`、`fixture:icon/N`，
// 测试里换成生成的 data: URL。
import Foundation
import SwitcherCore

struct Scenario {
    let name: String
    var count = 8
    var selection: Int? = 1
    var style = PanelStyle.liquidGlass
    var dark = false
    var scope = SwitcherScope.allApps
    var reduceTransparency = false
    var increaseContrast = false
    var thumbnails = true
    var screen = (width: 1440.0, height: 900.0)
}

let titles = [
    "梭影 — README.md", "Safari — Apple 开发者文档：ScreenCaptureKit 与窗口截图的最佳实践",
    "终端 — zsh — 120×40", "备忘录", "访达 — 下载", "Xcode — Suoying.xcodeproj",
    "预览 — 设计稿-方案C.png", "日历", "邮件 — 收件箱（3 封未读）", "音乐",
]
let apps = ["梭影", "Safari 浏览器", "终端", "备忘录", "访达", "Xcode", "预览", "日历", "邮件", "音乐"]

func items(for scenario: Scenario) -> [SwitcherUIState.Item] {
    (0..<scenario.count).map { index in
        let app = scenario.scope == .frontApp ? 1 : index % apps.count
        return SwitcherUIState.Item(
            id: "fixture-\(index)",
            title: scenario.scope == .frontApp ? "Safari — 标签页 \(index + 1)" : titles[index % titles.count],
            appName: apps[app],
            icon: "fixture:icon/\(app % 4)",
            thumbnail: scenario.thumbnails ? "fixture:thumb/\(index % 6)" : nil,
            minimized: index == 3
        )
    }
}

func state(for scenario: Scenario) -> SwitcherUIState {
    let appearance = PanelAppearance.resolve(
        style: scenario.style,
        reduceTransparency: scenario.reduceTransparency,
        increaseContrast: scenario.increaseContrast,
        reduceMotion: false
    )
    let layout = PanelGeometry.layout(
        itemCount: scenario.count,
        availableWidth: scenario.screen.width,
        availableHeight: scenario.screen.height,
        metrics: PanelDimensions.metrics
    )
    return SwitcherUIState(
        seq: 1, presented: true, scope: scenario.scope, items: items(for: scenario),
        selection: scenario.selection, scrollToSelection: true,
        appearance: .init(appearance, dark: scenario.dark), layout: layout,
        strings: .init(empty: "当前桌面没有可切换的窗口", scopeAll: "当前桌面全部窗口", minimized: "已收起")
    )
}

struct Fixture: Encodable {
    let name: String
    let dark: Bool
    let windowWidth: Double
    let windowHeight: Double
    let state: SwitcherUIState
}

let scenarios: [Scenario] = [
    Scenario(name: "glass-light-8"),
    Scenario(name: "glass-dark-8", dark: true),
    Scenario(name: "paper-light-8", style: .paper),
    Scenario(name: "paper-dark-8", style: .paper, dark: true),
    Scenario(name: "glass-light-1", count: 1, selection: 0),
    Scenario(name: "glass-light-empty", count: 0, selection: nil),
    Scenario(name: "paper-dark-empty", count: 0, selection: nil, style: .paper, dark: true),
    Scenario(name: "glass-light-30-scroll", count: 30, selection: 22),
    Scenario(name: "glass-light-same-app", count: 3, selection: 0, scope: .frontApp),
    Scenario(name: "glass-light-contrast", increaseContrast: true),
    Scenario(name: "paper-light-reduce-transparency", style: .paper, reduceTransparency: true),
    Scenario(name: "glass-dark-no-thumbnails", dark: true, thumbnails: false),
]

let fixtures = scenarios.map { scenario -> Fixture in
    let built = state(for: scenario)
    let margin = built.dimensions.windowMargin
    return Fixture(
        name: scenario.name, dark: scenario.dark,
        windowWidth: built.layout.contentWidth + margin * 2,
        windowHeight: built.layout.contentHeight + margin * 2,
        state: built
    )
}

let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
FileHandle.standardOutput.write(try encoder.encode(fixtures))
FileHandle.standardOutput.write(Data("\n".utf8))
