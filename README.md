# 梭影 Suoying

macOS 菜单栏小工具：按 `⌘Tab` 呼出多行大缩略图切换器，只列当前桌面（Space）的窗口（外加其他 Space 上的全屏窗口），松开 `⌘`（或直接点击卡片）切过去。

> 这是 MVP（对应 `../switcher-dock-plan.md` 第 0 节第 4 条、1.1 节 MVP 行、5.2 节第 1–3 周的切换器部分）。
> 构建、运行、权限、签名公证和手动测试清单见 [BUILD.md](BUILD.md)。

## 名字、图标、外观

- **名字**：梭影（Suoying）。「梭」是织布的梭子，在经线间来回穿行；「影」是窗口的影子（缩略图）。合起来是「在窗口之间来回穿梭」。英文界面用拼音 Suoying。上线前请自行做商标检索。
- **图标**：宣纸色圆角方底上，三块错位叠放的墨色半透明窗格；一枚朱砂红织梭从左下斜穿到右上，梭身中间留一个穿线孔。占位图由 `tools/make_icon.py`（Pillow）程序化生成，可直接替换 `App/Resources/Assets.xcassets/AppIcon.appiconset` 里的 PNG。菜单栏图标是同一母题的 18pt 单色模板图（`App/Sources/App/StatusIcon.swift` 用 `NSBezierPath` 矢量绘制「叠窗 + 斜穿织梭」，随菜单栏明暗自动反色；绘制失败时回退 SF Symbol `rectangle.on.rectangle.angled`）。
- **界面风格「宣纸与朱砂」· 方案 C「画卷朱批」（沉浸大预览 + 零冗余分工）**：整个界面只有朱砂红一个强调色，每样信息只出现一次——
  - **顶部朱批聚焦栏**：贴着托盘顶边的全宽编辑栏（不套玻璃胶囊），左侧 30pt 应用图标；中间第一行是当前窗口的**完整标题**（13.5pt 半粗，已收起的窗口后面跟一枚「已收起」轻胶囊），第二行是「应用名 · 模式说明」（`⌘Tab` 显示「当前桌面全部窗口」，`` ⌘` `` 只显示应用名）。下方一道两端渐隐的细墨线。
  - **大缩略图卡片**（216 × 168pt，其中缩略图 216 × 138）：应用图标收进缩略图**内部左下角**（22pt 图标 + 圆角暗衬底），卡片下方**只写单行窗口标题**（中间省略），不再重复应用名；已收起的窗口缩略图降饱和（0.28），右上角叠「已收起」暗胶囊微标；异步截图到达时轻柔淡入（0.15 秒）。
  - **选中态**：液态玻璃风格的选中卡片外包一圈玻璃光晕（类似系统 `⌘Tab`），缩略图不抬起；宣纸风格的选中缩略图抬起 5pt、放大 1.02、2pt 朱砂描边 + 柔和朱砂阴影。选中标题加粗，浅色与未选中同色、深色为纯白；未选中卡片略缩小（0.97）并轻微变淡。
  - **没有页码和底部操作说明**：面板只有聚焦栏和卡片网格。没有可切换窗口时，空状态是「朱砂小竖线 + 衬线文案」。
  - 多行时末行居中；超出屏幕高度时网格纵向滚动，上下边缘只在那一侧还有内容时柔和渐隐 14pt。
- **面板风格（菜单栏 → 面板风格）**：
  - **液态玻璃「凝露」**（默认）：**清透折光边 + 凝实磨砂芯**。底层是一整块圆角 30pt 的 `.glassEffect(.regular.tint(...))` 托盘，染色压到很淡（浅色暖白 0.10 / 深色中性墨 0.18），也不自绘高光描边，让系统的边缘折射与镜面高光完整透出来；托盘内离边 16pt 有一块边缘羽化的「凝实芯」（浅色素绢暖白 0.50 / 深色松烟墨 0.55）托住文字，芯外一圈就是清透的折光边。**选中卡片底下垫一块高透玻璃光晕**（`.clear` 玻璃 + 极淡提亮，外扩 8pt、圆角与缩略图同心），它是网格的最底层，卡片始终画在它上面，只靠折光边把选中项托出来、不遮住缩略图；换选中项时光晕跟着滑过去。光晕不进 `GlassEffectContainer`：容器会把内部玻璃合到同一层统一绘制，光晕会被抬到卡片上方。聚焦栏和缩略图都是内容层。托盘出现 / 消失走 `.materialize`。
    - 面板会成为 key 窗口（不激活本 App），让玻璃呈现激活外观；回退开关是 `SwitcherPanel.becomesKeyWindow`。
  - **宣纸**：不透明纸色整块底子（浅色米白 / 深色松烟墨）+ 发丝描边 + 投影，不用任何材质模糊；未选中缩略图带极轻的纸面贴边投影，白底窗口不会与米白纸面融成一片。
  - 切换后下次呼出面板生效。
  - **无障碍**（三项同时读 SwiftUI 环境值和 `NSWorkspace`，任一为真就算开启）：
    - 「减少透明度」：玻璃保持，由系统变得更磨砂；未选中缩略图不再变淡，改用降饱和区分；描边加粗（选中 2.4pt / 未选中 1.5pt），角标衬底改为更实的暗色。
    - 「增强对比度」：同上保持不透明 + 降饱和 + 加粗描边，次级文字与分隔线加深；玻璃托盘与选中光晕补一道 1.5pt 描边（光晕改用 `.regular` 玻璃），凝实芯加厚。
    - 「减少动态效果」：选中卡片不放大、不抬起，选中光晕直接跳到新卡片、不流动，选中态即时切换（无弹性），托盘不做 materialize，只有短暂淡入淡出，缩略图直接替换、不淡入。
  - 所有尺寸的单一来源是 `Sources/SwitcherCore/PanelDimensions.swift`，视图（`SwitcherMetrics`）与窗口尺寸计算（`PanelGeometry`）共用并有单测。

## 快捷键

| 按键 | 作用 |
| --- | --- |
| `⌘Tab` / `⌘⇧Tab` | 呼出（正向 / 反向）；按住 `⌘` 时继续按则前后移动，循环 |
| `⌘←` / `⌘→` | 会话中前后移动 |
| 松开 `⌘` 或 `⌘↩` | 聚焦选中的窗口 |
| `⌘↑` / `⌘↓` | 多行时上下切行 |
| `⌘Esc` | 取消 |
| `` ⌘` `` / `` ⌘⇧` `` | 只在前台应用的窗口之间切换（菜单里可关） |

通过公开 API `CGEvent.tapCreate` 接管 `⌘Tab` 与 `` ⌘` ``；会话期间会拦截其余未绑定的 `⌘ + 键`（如 `⌘Q` / `⌘W` / `⌘H`），防止穿透误操作前台应用。在密码框等触发系统安全输入（Secure Input）的场景下，macOS 会屏蔽第三方事件拦截，此时 `⌘Tab` 自然回退到系统原生切换器。

**鼠标**（按住 `⌘` 期间）：

- **点击**任意卡片：立即切到该窗口。
- **悬停**：鼠标**真的移动过**之后，指到哪张卡片就选中哪张，再松开 `⌘` 切过去。面板刚弹出时停在屏幕中央的静止指针不会抢走键盘的初始选中项；键盘切换导致网格滚动、卡片从静止指针下滑过时也不会改写选中项（`PointerHoverGate`）。悬停改写的选中项不触发自动滚动。

## 菜单栏与权限引导

- 菜单分四组：顶部状态「梭影 <版本> · ⌘Tab 呼出」（热键监听失败时下方仍有告警）/ 行为与风格 / 权限与更新 / 退出。每次打开菜单前检查权限，缺少辅助功能或屏幕录制时显示「权限与引导…（待授权）」。
- 权限引导窗：透明标题栏、宣纸底色贯通到顶，标题区带应用图标；两项权限各一张轻描边圆角卡片，已授权为玉色对勾与徽标并收起按钮，未授权为琥珀色「待授权」标；两项都授权后底部显示「一切就绪，现在按住 ⌘ 再按 Tab 试试看」。权限轮询只在引导窗可见时进行，关窗即停。

## 检查更新与发版

- **菜单栏入口**：菜单栏提供「检查更新…」与「自动检查更新」开关（默认开启）。
- **自动检查**：每次启动约 30 秒后在后台检查一次，所以重启一下就会查；运行中距上次成功检查满 6 小时再查。网络或服务异常时静默不打扰。同一新版本（按 `versionCode`）只自动提醒一次，手动检查不受这个限制。
- **界面更新**（用 nsh 界面时）：检查时如果发现新的界面包，就静默下载并换上，不弹窗。手动「检查更新…」会等界面也更新完，再在提示里说明结果。菜单顶部第二行显示当前界面的版本和来源（随 App 自带 / 已单独更新 / 开发目录）。
- **更新机制**：
  1. 先直接读取 `https://github.com/yinerx/suoying-release/releases/latest/download/latest.json`（跟随跳转）；
  2. 仅在网络异常、403 / 429 或 5xx 等可重试失败时，回退至 GitHub Release API（`api.github.com/repos/yinerx/suoying-release/releases/latest`）查找名为 `latest.json` 的附件再解析（绝不拿 `tag_name` 比版本）；403 / 429 时给出「换个网络或稍后再试」的中文提示；
  3. 只比较 `versionCode` 整数判断是否有新版，只从 `latest.json` 的 `downloadUrl`（强制 `https`）下载，所有请求均带 `User-Agent: Suoying/<versionName> (macOS)`；
  4. 下载解压后校验可选 SHA-256、核对 `CFBundleVersion` 与 `CFBundleIdentifier`，并用 `Security.framework` 公开 API 比对代码签名。签名校验通过，或当前运行的是 ad-hoc / 未签名构建而无法比对签名身份时，会自动替换当前运行的 App 并重新打开；代码签名或应用标识不一致则拒绝安装并删除临时文件；目标所在目录不可写或无法启动替换脚本时，退回在访达中显示新版由用户手动安装。
  5. 本机构建和发布版都用固定的自签名证书「Suoying Signing」签名（`tools/make-signing-cert.sh` 生成），designated requirement 绑定证书而不是 cdhash，所以重新构建、App 内更新后辅助功能与屏幕录制授权都保留；从 ad-hoc 版本切换过来时需要最后重新授权一次。见 [BUILD.md](BUILD.md#2-生成工程并构建)。
  6. 用 nsh 界面（菜单里的实验开关）时，切换面板的界面还可以单独更新：推 `ui-<build>` tag 发一个签名界面包，App 检查更新时静默下载、校验签名后热重载，不换 App、不重启、不重新授权。见 [BUILD.md](BUILD.md#64-只更新界面nsh-签名界面包不换-app不重新授权)。
- **自动发版**：推 tag 时由 `.github/workflows/build.yml` 自动测试、构建、生成 `latest.json` 并通过 `gh release create` 创建 Release（挂载固定文件名的 `Suoying.zip` 与 `latest.json`）。完整发版步骤、`latest.json` 字段示例与测试清单见 [BUILD.md](BUILD.md#6-发版与-app-内检查更新)。

```json
{
  "versionCode": 2,
  "versionName": "0.0.2",
  "changelog": "- 新增 App 内检查更新",
  "downloadUrl": "https://github.com/yinerx/suoying-release/releases/download/0.0.2/Suoying.zip",
  "sha256": "<64位十六进制SHA-256>",
  "minimumSystemVersion": "26.0",
  "publishedAt": "2026-12-03T02:30:00Z"
}
```

## 结构

```
Package.swift            SwiftPM：纯逻辑模块 SwitcherCore + 单测 + 开发工具 suoying-ui-fixtures
project.yml              XcodeGen：App + SwitcherCore 框架 + 单测 bundle
Sources/SwitcherCore/    纯逻辑（只依赖 Foundation 与 Swift 标准库）
  WindowModel.swift        窗口身份、矩形、AX / CG 快照、候选
  WindowMatcher.swift      AX 窗口 ↔ CGWindowList 窗口按位置配对（替代私有 _AXUIElementGetWindow）
  WindowFilter.swift       过滤规则（当前 Space、最小化、隐藏、零尺寸、自身、layer≠0 …）
  WindowOrdering.swift     MRU 列表、排序、WindowListBuilder（配对→过滤→排序）
  SelectionNavigator.swift 选中项移动 / 循环 / 列表刷新后保持选中
  SwitcherStateMachine.swift 按键 + 鼠标悬停 / 点击状态机（纯函数）
  KeyEventRouter.swift     全局键盘事件路由（⌘Tab / ⌘` 匹配、会话期防穿透拦截、keyUp 配对）
  ThumbnailSizing.swift    缩略图像素尺寸
  PanelAppearance.swift    面板风格偏好 + 减少透明度 / 增强对比度 / 减少动态效果 → 渲染方式
  PanelGeometry.swift      面板窗口尺寸（内容区 + 四周透明边）、多行换行与纵向滚动
  PanelDimensions.swift    方案 C 全部尺寸的单一来源（卡片 / 聚焦栏 / 透明边）
  SpotlightInfo.swift      会话范围（全部窗口 / 同应用）
  PointerHoverGate.swift   鼠标悬停防误触
  ScrollEdgeFade.swift     纵向滚动上下边缘渐隐决策
  UpdateManifest.swift     latest.json 解析与 https 下载地址校验
  UpdatePolicy.swift       版本整数比较、错误分类、回退策略、24h 调度、提示去重、SHA-256 校验
  UpdateChecker.swift      主源 / 备用 Release API 检查流程与请求头构造
  CodeSignatureVerdict.swift 代码签名比对裁决
  UpdateInstaller.swift    自动替换决策（签名 / Bundle ID / 目录可写）与替换脚本生成
  SwitcherUIState.swift    nsh 界面协议：宿主推给界面的状态 JSON、界面回传的消息
  UISource.swift           界面引擎开关（SwiftUI / nsh）与界面来源优先级
  UIPackageUpdate.swift    latest.json 的 ui 段与「只换界面」的更新决策
  OnboardingUIState.swift  nsh 权限引导页协议：状态 JSON 与回传消息
Tests/SwitcherCoreTests/ XCTest 单测
App/
  Info.plist, Suoying.entitlements
  Resources/               Assets、zh-Hans / en 文案
  Sources/App/             入口、菜单栏、偏好、文案、配色
  Sources/Permissions/     权限检测与首启引导
  Sources/Core/            AX 封装、窗口枚举、WindowStore（缓存 + MRU + AXObserver）、聚焦、缩略图
  Sources/Switcher/        CGEventTap 热键、修饰键监听、控制器、面板、SwiftUI 视图
                           （SwitcherViews 根视图与网格 / SwitcherSpotlightBar 朱批聚焦栏 /
                            SwitcherWindowCard 卡片 / SwitcherEmptyState 空状态 / SwitcherMetrics 尺寸与动效）
  Sources/Update/          URLSession 网络层、更新控制器、下载解压准备、Security 签名检查、替换重启、进度小窗、界面包静默更新（UIPackageUpdater）
  Sources/UIHost/          nsh 界面宿主（实验）：桥接封装 NshSurface、界面来源选择与加载、签名界面包的安装 / 回滚、
                           缩略图 / 图标落盘、切换面板与权限引导页两个宿主
bridge/                  Rust 静态库：把 nsh 的 macOS AppView 以 C ABI 暴露给 Swift（import SuoyingUIBridge）
ui/                      nsh 界面工程（TSX）：切换面板与权限引导页，逐项移植自现有 SwiftUI 视图；tests/ 是截图与交互测试
distribution/ExportOptions.plist   Developer ID 导出配置
tools/make_icon.py                 占位图标生成脚本
tools/make-signing-cert.sh         在 Mac 上生成固定签名身份「Suoying Signing」（自签名代码签名证书）
tools/make-ui-keys.sh              生成 nsh 界面包的签名密钥（根 / 发布）与根公钥 ui-root.pub
tools/build-ui.sh                  把 ui/ 打包成 bundle.js + app.json + capabilities.json（Xcode 预构建脚本调用）
tools/install-ui-dev.sh            只改界面时：打包到开发目录，运行中的 Debug 版自动重新加载（Debug 版的「界面开发」菜单会自动做）
tools/ui-snapshots.sh              Linux 上把界面渲染成截图（ui-fixtures 生成状态、make_ui_fixture_images.py 生成假图）
docs/nsh-spike.md                  nsh 可行性探针记录与待 Mac 实测项
docs/HANDOFF-nsh.md                nsh 重构的交接说明：架构、数据流、开发循环、发版、待办
```

## 只用公开 API

没有 `@_silgen_name`、没有 CGS* / SLS* / `_AXUIElementGetWindow` / `_AXUIElementCreateWithRemoteToken` / `GetProcessForPID`，也没有读未公开的 `AXFullScreen` 属性。
用到的：AX（ApplicationServices）、`CGWindowListCopyWindowInfo`、`CGEvent.tapCreate`、`CGEventSource.flagsState`、ScreenCaptureKit、`NSRunningApplication.activate`、`NSEvent` 监听、`URLSession`、`CryptoKit`（`SHA256`）、`Security.framework`（`SecCodeCopySelf`、`SecStaticCodeCreateWithPath`、`SecCodeCopySigningInformation`、`SecCodeCopyDesignatedRequirement`、`SecStaticCodeCheckValidity`）。

## 许可

AltTab、DockDoor 是 GPL-3.0，本项目只参考了方案文档里转述的思路，没有复制它们的代码。
