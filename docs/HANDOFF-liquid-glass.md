# 交接：梭影 Suoying —— 切换面板支持 Liquid Glass

> 这是全新会话的唯一上下文。先读本文，再读仓库代码（尤其 `App/Sources/Switcher/`、`App/Sources/App/Theme.swift`、`Preferences.swift`、`StatusMenuController.swift`）。需要背景时可选读 `/workspace/tangrid-clone/switcher-dock-plan.md`。

## 1. 项目目标
原生 Swift macOS App「梭影 / Suoying」（Bundle ID `io.github.yinerx.suoying`，菜单栏 App，LSUIElement），复刻 Tangrid 的两项功能：窗口级切换器 + Dock 悬停预览。当前只完成切换器 MVP；Dock 预览尚未开始，本次也不做。

## 2. 硬性约束
- 只用公开 API，**禁止私有 API**（CGS*/SLS*/`_AXUIElement*`/`@_silgen_name`、未公开的 AX 属性等）。
- **不接管系统 ⌘Tab**；热键是 Carbon `RegisterEventHotKey` 的 `⌥Tab` / `⌥⇧Tab` / `` ⌥` ``。
- 最低系统 **macOS 26.0**（用户机器：MacBook Air M4，macOS 27.2.1，Xcode 27.2，Swift 6.4.2）。
- 分发：Developer ID 签名 + 公证，不上 App Store；非沙盒，Hardened Runtime。
- AltTab、DockDoor、Loop 是 GPL-3.0：**只借思路，不拷代码**。
- 名称、图标、界面必须原创；**不要模仿 Tangrid 的蓝色玻璃/染色、卡片版式（标题栏在缩略图上方、选中底板、彩色红绿灯）**。
- 任何函数圈复杂度 ≤ 10，超过就拆。
- 纯逻辑放 `Sources/SwitcherCore`（只依赖标准库）并写单元测试（XCTest）。
- git 作者：`yinerx <195466627+yinerx@users.noreply.github.com>`；不打 tag、不发版、不提交任何密钥。

## 3. 架构 / 文件地图
- `Sources/SwitcherCore/`（SwiftPM 库 + Xcode framework）：`WindowModel`、`WindowFilter`（仅当前 Space、最小化/隐藏开关）、`WindowMatcher`（AX 窗口 ↔ CGWindowList 按位置尺寸配对）、`WindowOrdering`（MRU 再按前后层级）、`SelectionNavigator`、`SwitcherStateMachine`（按键状态机）、`ThumbnailSizing`。
- `Tests/SwitcherCoreTests/`：58 个 XCTest。
- `App/Sources/App/`：`AppDelegate`、`StatusMenuController`（菜单栏菜单，含开关项）、`Preferences`（UserDefaults 键与默认值）、`L10n`（中/英文案，`App/Resources/*.lproj`）、`Theme`（「宣纸与朱砂」配色：paper / paperTint / cinnabar，圆角常量）。
- `App/Sources/Permissions/`：权限检测与首启引导窗口。
- `App/Sources/Core/`：`AXClient`、`AXObserverHub`、`WindowEnumerator`、`WindowStore`、`FocusService`（AXRaise + activate）、`Thumbnails/`（ScreenCaptureKit）。
- `App/Sources/Switcher/`：`HotkeyCenter`、`ModifierWatcher`、`SwitcherController`、`SwitcherPanel`（NSPanel，尺寸计算 `frame(itemCount:on:)`）、`SwitcherViewModel`、`SwitcherViews`（SwiftUI：`SwitcherView` 横向卡片条 + `WindowCard`；标题在缩略图下方、App 图标压在角上、选中卡片抬起 + 朱砂标题 + 下方短红线；面板背景目前是半透明纸色 + 材质）。
- 配置：`project.yml`（XcodeGen，target `Suoying` + `SwitcherCore` + `SwitcherCoreTests`）、`Package.swift`、`App/Info.plist`、`App/Suoying.entitlements`、`BUILD.md`、`README.md`。

## 4. 当前状态
- 基线提交 `01859b9`（main）。
- 用户 Mac 上：`swift test` 58/58 通过；`xcodebuild test` 58/58 通过；Debug 构建成功（ad-hoc 签名）。
- **用户已亲自测试：切换面板展示应用/窗口详情的效果符合他要的。** 所以现有布局、交互、信息内容不要改坏。

## 5. 构建 / 同步流程（由调度方执行，你不需要也不能执行 Mac 命令）
- 本机（Linux，无 Swift 工具链）**不能编译**。你在 `/workspace/tangrid-clone/app` 改代码并本地 commit；调度方负责 push 到私有仓库 `github.com/yinerx/suoying` 的 main，然后在 Mac 的 `/Users/rhazen/Developer/suoying` 执行 `git pull` + `/Users/rhazen/Developer/suoying-logs/run.sh <轮次>`（xcodegen generate → swift test → xcodebuild test → Debug build，ad-hoc 签名）。
- 如有编译/测试错误，调度方会把日志贴回本会话，你再修。**不要声称编译通过或真机测试过。**

## 6. 本次任务：切换面板支持 Liquid Glass
- 用 macOS 26 原生公开 API 给切换面板加 Liquid Glass：SwiftUI `.glassEffect(...)` / `GlassEffectContainer`，或 AppKit `NSGlassEffectView`（任选或组合，说明理由）。不用私有 API。
- 美学由你决定，但要原创，并与「宣纸与朱砂」品牌协调（例如朱砂只作选中强调）；不要 Tangrid 的蓝色染色和卡片版式。
- 加一个设置开关（若代价低）：「液态玻璃 / 宣纸」两种面板风格，放在现有菜单栏菜单里，存 UserDefaults，默认值你定并说明。
- 无障碍：系统开启「减少透明度」(`accessibilityReduceTransparency`) 时用实心背景回退；开启「增强对比度」(`accessibilityDisplayShouldIncreaseContrast` / `colorSchemeContrast == .increased`) 时加强描边/对比。注意面板是非激活 NSPanel，SwiftUI 环境值或 `NSWorkspace` 通知要能生效。
- 缩略图必须保持清晰可读，玻璃只作背景/容器；深浅色都要好看。
- 可把「选哪种背景」的纯决策逻辑（风格偏好 + 减少透明度 + 增强对比度 → 渲染模式）放进 SwitcherCore 并加单元测试。
- 更新 README/BUILD.md 中的相关说明与手动测试清单。
- 完成后本地 commit（作者见上），不 push。最后报告：改了哪些文件、实现了什么、默认值、用户如何切换与查看、未验证项。
