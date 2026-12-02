# 梭影 Suoying

macOS 菜单栏小工具：按 `⌥Tab` 呼出横向缩略图切换器，只列当前桌面（Space）的窗口，松开 `⌥` 切过去。

> 这是 MVP（对应 `../switcher-dock-plan.md` 第 0 节第 4 条、1.1 节 MVP 行、5.2 节第 1–3 周的切换器部分）。
> 构建、运行、权限、签名公证和手动测试清单见 [BUILD.md](BUILD.md)。

## 名字、图标、外观

- **名字**：梭影（Suoying）。「梭」是织布的梭子，在经线间来回穿行；「影」是窗口的影子（缩略图）。合起来是「在窗口之间来回穿梭」。英文界面用拼音 Suoying。上线前请自行做商标检索。
- **图标**：宣纸色圆角方底上，三块错位叠放的墨色半透明窗格；一枚朱砂红织梭从左下斜穿到右上，梭身中间留一个穿线孔。占位图由 `tools/make_icon.py`（Pillow）程序化生成，可直接替换 `App/Resources/Assets.xcassets/AppIcon.appiconset` 里的 PNG。菜单栏图标暂用 SF Symbol `rectangle.on.rectangle.angled`。
- **界面风格「宣纸与朱砂」**：未选中的卡片略缩小、变淡，选中的卡片微微抬起，并由一枚朱砂「印」标出（两种面板风格的具体画法见下）。整个界面只有朱砂红一个强调色。提示语用短句：「松开 ⌥ 前往 · Tab / ← → 挑选 · Esc 作罢」。
- **面板风格（菜单栏 → 面板风格）**：
  - **液态玻璃**（默认）：窗口完全透明、没有整块背景，玻璃只给三类浮在上层的小元素，全部放在同一个 SwiftUI `GlassEffectContainer` 里：
    - **名签**：每张卡片的标题 + App 名直接放在 `.glassEffect(.regular, in: Capsule())` 上，`glassEffectID` 以窗口身份为 ID；
    - **「印」**：一颗朱砂点放在小玻璃胶囊上，所有卡片共用一个 `glassEffectID`，静止时与选中名签融成一滴，选中项变化时用弹性动画从旧名签脱开、流到新名签上融合；
    - **提示条**：底部操作提示放在玻璃胶囊上。
    - 面板出现 / 消失时名签和提示条以 `.materialize` 过渡；玻璃不染色、不描边、不加自画阴影，边缘折光和高光交给系统；窗口四周留 24pt 透明边，不裁掉高光。缩略图是内容层，不上玻璃。玻璃上的选中标题用粗体（不用朱砂字），朱砂只留在「印」和缩略图选中描边上。
    - 面板会成为 key 窗口（不激活本 App），让玻璃呈现激活外观；回退开关是 `SwitcherPanel.becomesKeyWindow`。
  - **宣纸**：不透明纸色整块底子（浅色米白 / 深色松烟墨）+ 发丝描边 + 投影，朱砂标题 + 朱砂短线；不用任何材质模糊。
  - 切换后下次呼出面板生效。
  - **无障碍**（三项同时读 SwiftUI 环境值和 `NSWorkspace`，任一为真就算开启）：
    - 「减少透明度」：玻璃保持，由系统变得更磨砂；未选中缩略图不再变淡，改用降饱和区分。
    - 「增强对比度」：玻璃的对比边框由系统画；缩略图描边加粗加深，未选中卡片不变淡（降饱和），选中描边为实色朱砂。
    - 「减少动态效果」：不缩放、不抬起，「印」直接跳到新位置，出现 / 消失只做短暂淡入淡出、不做玻璃 materialize。

## 快捷键

| 按键 | 作用 |
| --- | --- |
| `⌥Tab` / `⌥⇧Tab` | 呼出（正向 / 反向）；按住 `⌥` 时继续按则前后移动，循环 |
| `⌥←` / `⌥→` | 会话中前后移动 |
| 松开 `⌥` 或 `⌥↩` | 聚焦选中的窗口 |
| `⌥Esc` | 取消 |
| `` ⌥` `` / `` ⌥⇧` `` | 只在前台应用的窗口之间切换（菜单里可关，见 BUILD.md 关于死键的说明） |

不接管系统 `⌘Tab`。

## 结构

```
Package.swift            SwiftPM：只描述纯逻辑模块 SwitcherCore + 单测
project.yml              XcodeGen：App + SwitcherCore 框架 + 单测 bundle
Sources/SwitcherCore/    纯逻辑（只依赖 Swift 标准库）
  WindowModel.swift        窗口身份、矩形、AX / CG 快照、候选
  WindowMatcher.swift      AX 窗口 ↔ CGWindowList 窗口按位置配对（替代私有 _AXUIElementGetWindow）
  WindowFilter.swift       过滤规则（当前 Space、最小化、隐藏、零尺寸、自身、layer≠0 …）
  WindowOrdering.swift     MRU 列表、排序、WindowListBuilder（配对→过滤→排序）
  SelectionNavigator.swift 选中项移动 / 循环 / 列表刷新后保持选中
  SwitcherStateMachine.swift 按键状态机（纯函数）
  ThumbnailSizing.swift    缩略图像素尺寸
  PanelAppearance.swift    面板风格偏好 + 减少透明度 / 增强对比度 / 减少动态效果 → 渲染方式
  PanelGeometry.swift      面板窗口尺寸（内容区 + 四周透明边）
Tests/SwitcherCoreTests/ XCTest 单测
App/
  Info.plist, Suoying.entitlements
  Resources/               Assets、zh-Hans / en 文案
  Sources/App/             入口、菜单栏、偏好、文案、配色
  Sources/Permissions/     权限检测与首启引导
  Sources/Core/            AX 封装、窗口枚举、WindowStore（缓存 + MRU + AXObserver）、聚焦、缩略图
  Sources/Switcher/        Carbon 热键、修饰键监听、控制器、面板、SwiftUI 视图
distribution/ExportOptions.plist   Developer ID 导出配置
tools/make_icon.py                 占位图标生成脚本
```

## 只用公开 API

没有 `@_silgen_name`、没有 CGS* / SLS* / `_AXUIElementGetWindow` / `_AXUIElementCreateWithRemoteToken` / `GetProcessForPID`，也没有读未公开的 `AXFullScreen` 属性。
用到的：AX（ApplicationServices）、`CGWindowListCopyWindowInfo`、`CGEventSource.flagsState`、ScreenCaptureKit、Carbon `RegisterEventHotKey`、`NSRunningApplication.activate`、`NSEvent` 监听。

## 许可

AltTab、DockDoor 是 GPL-3.0，本项目只参考了方案文档里转述的思路，没有复制它们的代码。
