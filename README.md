# 梭影 Suoying

macOS 菜单栏小工具：按 `⌥Tab` 呼出横向缩略图切换器，只列当前桌面（Space）的窗口，松开 `⌥` 切过去。

> 这是 MVP（对应 `../switcher-dock-plan.md` 第 0 节第 4 条、1.1 节 MVP 行、5.2 节第 1–3 周的切换器部分）。
> 构建、运行、权限、签名公证和手动测试清单见 [BUILD.md](BUILD.md)。

## 名字、图标、外观

- **名字**：梭影（Suoying）。「梭」是织布的梭子，在经线间来回穿行；「影」是窗口的影子（缩略图）。合起来是「在窗口之间来回穿梭」。英文界面用拼音 Suoying。上线前请自行做商标检索。
- **图标**：宣纸色圆角方底上，三块错位叠放的墨色半透明窗格；一枚朱砂红织梭从左下斜穿到右上，梭身中间留一个穿线孔。占位图由 `tools/make_icon.py`（Pillow）程序化生成，可直接替换 `App/Resources/Assets.xcassets/AppIcon.appiconset` 里的 PNG。菜单栏图标暂用 SF Symbol `rectangle.on.rectangle.angled`。
- **界面风格「宣纸与朱砂」**：面板是暖白（浅色模式）/ 松烟墨（深色模式）半透明纸面，22pt 连续圆角，细发丝描边；未选中的卡片略缩小、变淡，选中的卡片微微抬起，标题变朱砂红，下方出现一枚朱砂「印」条。整个界面只有朱砂红一个强调色。提示语用短句：「松开 ⌥ 前往 · Tab / ← → 挑选 · Esc 作罢」。
- **面板风格（菜单栏 → 面板风格）**：
  - **液态玻璃**（默认）：macOS 26 Liquid Glass（SwiftUI `glassEffect(.regular.tint(…), in:)`），只用作面板背景层，叠一层极淡的暖白 / 松烟墨纸色，不染蓝；缩略图、标题、朱砂印条都画在玻璃之上，不被折射。选中强调仍然只有朱砂。
  - **宣纸**：MVP 原样式（`ultraThinMaterial` + 纸色叠层 + 投影）。
  - 默认选液态玻璃：App 最低就是 macOS 26，面板与系统界面的材质一致；版式、交互完全不变，只换底子，不喜欢可在菜单里一键切回宣纸。切换后下次呼出面板生效。
  - **无障碍**：系统开启「减少透明度」时，不论选哪种风格都改用不透明纸色背景；开启「增强对比度」时，面板与缩略图描边加粗加深，未选中卡片不再明显变淡，选中描边改为实色朱砂。两项设置同时读 SwiftUI 环境值和 `NSWorkspace`（每次呼出时读取），以免非激活面板拿不到环境值。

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
  PanelAppearance.swift    面板风格偏好 + 减少透明度 / 增强对比度 → 渲染方式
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
