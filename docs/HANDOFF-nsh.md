# nsh 重构交接说明

分支 `nsh-refactor`。目标两条：

1. 在 Linux 上就能渲染、截图检查界面改动；
2. Mac 上授权一次后，界面类的更新不再要求重新授权。

> 这些代码都写在 Linux 上，**还没有在 Mac 上编译或运行过**，以 Mac 实测为准，见 [nsh-spike.md](nsh-spike.md) 的「待 Mac 实测」。

## 两个目标分别靠什么

| 目标 | 靠什么 | 位置 |
| --- | --- | --- |
| 重新构建 App 不丢授权 | 固定签名身份：自签名证书「Suoying Signing」，designated requirement 绑定证书而不是 cdhash | `tools/make-signing-cert.sh`、`project.yml`、BUILD.md 第 2 节 |
| 只改界面不碰 App | 切换面板与权限引导页由 nsh（TSX）渲染。界面包可以放在 `.app` 之外单独换：开发时用开发目录，发版时用签名界面包 | `ui/`、`bridge/`、`App/Sources/UIHost/` |
| Linux 上看界面 | nsh 的 GTK 后端 + `nsh test --target linux` 截图，状态由 SwitcherCore 现算 | `tools/ui-snapshots.sh` |

## 架构

```
Swift（原生内核，需要系统权限的都在这里）           nsh（界面，ui/）
──────────────────────────────────────           ─────────────────────────
CGEventTap ⌘Tab · AX 窗口 · ScreenCaptureKit
SwitcherController / SwitcherViewModel
        │ objectWillChange（同一轮 run loop 合并）
        ▼
NshSwitcherHost ── state(SwitcherUIState JSON) ──▶ App.tsx → Switcher
  UIImageStore：缩略图 / 图标写成文件，传路径        （玻璃托盘、聚焦栏、卡片网格）
        ◀── hover / click / frame{seq} / ready ──
PermissionMonitor
        ▼
NshOnboardingHost ─ onboarding(OnboardingUIState) ▶ App.tsx → Onboarding
  SF Symbols / App 图标画成 PNG                     （两张权限卡片、页脚）
        ◀── request / openSettings / relaunch / done / layout{height} ──

NshSurface（Swift 封装）── C ABI ──▶ bridge/（Rust staticlib，nsh-platform-macos 的 AppView）
```

- **只用公开 API**：Rust 端只用 nsh 的公开接口与 AppKit；Swift 端没有新增私有 API。
- **协议**：两边各有一份，改动时一起改。
  - 切换面板：Swift 的 `SwitcherUIState` / `SwitcherUIMessage`，对应 TS 的 `ui/src/protocol.ts`。
  - 权限引导页：Swift 的 `OnboardingUIState` / `OnboardingUIMessage`，对应 TS 的 `ui/src/onboarding/protocol.ts`。
  - 协议版本是 `SwitcherUIState.protocolVersion`，即 TS 里的 `PROTOCOL_VERSION`。
  - 界面要发回宿主的消息名，都要列在 `ui/nsh.json` 的 `capabilities.host` 里。
- **布局**：不在 TS 里重算。行列拆分、每行居中偏移、滚动与否都由 `PanelGeometry` 算好下发，所以两边只有一份算法。
- **沙箱**：界面只能读 `${dataDir}`（`~/Library/Caches/io.github.yinerx.suoying/nsh/`），不能联网，也不能执行进程。

## Mac 与 Linux 渲染差异（写 TSX 时注意）

Linux 截图里正常，不代表 Mac 上也正常。已知的差异：

- **`filter` 只对图片生效**：
  - nsh 0.8.1 的 macOS 后端只把 `filter`（`blur()`、`saturate()` 等色彩矩阵）烤进 `<Image>` 自己的像素；
  - 普通 View 上只认 `filter: opacity()`，外层 View 的 filter 也不会传给里面的图片；
  - GTK 后端都支持，所以 Linux 截图看不出来。
  - 所以羽化用嵌套的渐变遮罩来做，见 `ui/src/feather.ts`；降饱和写在每张图片上。
- **`mask-image` 每个 View 只认第一张渐变**：要叠加两个方向的遮罩，就用两层 View 嵌套。
- **`glassEffect` 优先**：在 Mac 上，`glassEffect` 和 `backdropFilter` 同时设置时只用玻璃；`backdropFilter` 只在 Linux 预览和没有玻璃的系统上起作用。

## 界面从哪里加载（`UISourcePolicy`、`UISourceLoader`）

1. **开发目录**（只有 Debug 构建读）：`~/Library/Application Support/io.github.yinerx.suoying/ui-dev/`。Debug 版的「界面开发」菜单（`UIDevBuilder`）会盯着 `ui/` 源码自动重建到这里，也可以手动运行 `tools/install-ui-dev.sh`。运行中的 Debug 版会监视这个目录，并自动重新加载。
2. **签名界面包**：`…/ui/current.nshpkg`。用 App 内置的根公钥 `ui-root.pub` 校验，并且只有比自带界面新时才用。
3. **自带界面**：`Suoying.app/Contents/Resources/ui/`，随 App 一起签名，版本写在 `build.json`。

前一个来源加载失败就退到下一个。全部失败时，切换面板和引导页都退回 SwiftUI。

## 开发循环

| 改了什么 | 怎么看效果 |
| --- | --- |
| `ui/` 里的界面 | Linux：`tools/ui-snapshots.sh`，然后看 `ui/.snapshots/*.png`。Mac：什么都不用做。Debug 版的「界面开发 → 源码改动后自动重建」默认打开，保存后一两秒面板就换上新界面，不用重新构建，也不用重新授权 |
| SwitcherCore 纯逻辑 | `swift test`（Linux、Mac 都能跑） |
| Swift 宿主或原生内核 | Mac 上用 Xcode 构建。签名身份固定，授权保留 |
| `bridge/` | Mac 上用 Xcode 构建，由预构建脚本调 cargo。Linux 上能做的只有交叉 `cargo check` |

## 发版

- **App 版本**：照旧推 `x.y.z` tag，见 BUILD.md 6.1。自带界面打包进 `.app`。
- **只更新界面**：在 GitHub 上进入 Actions → UI Release → Run workflow。它会自动给 build 加一、提交、打 `ui-<build>` tag 并发布，见 BUILD.md 6.4。
  - 签名界面包会挂在一个不标为 latest 的 Release 上，同时改写最新 App Release 的 `latest.json`，写入 `ui` 段。
  - App 检查更新时静默下载，校验 sha256 和签名，等面板收起再热重载。
  - 新包 10 秒内画不出首帧，就回滚到上一版。
- **一次性准备**：
  - 运行 `tools/make-signing-cert.sh`，在 secrets 里填 p12。
  - 运行 `tools/make-ui-keys.sh`，在 secrets 里填发布密钥和证书，再提交根公钥，或者把根公钥填进仓库变量。
  - 证书和密钥都不进仓库。

## 还没做 / 刻意没做

- **还没在 Mac 上验证**：编译和链接、嵌入后的面板行为、玻璃效果、延迟、签名包加载。清单见 nsh-spike.md。
- **还没有基准截图**：没有 Mac 上 SwiftUI 版的截图做对照，现在的 TSX 版是照着 SwiftUI 源码逐项移植的。
- **SwiftUI 版暂时保留**，没有删除：
  - 涉及 `SwitcherViews`、`SwitcherWindowCard`、`SwitcherSpotlightBar`、`SwitcherEmptyState`、`SwitcherMetrics` 的视图部分，以及 `OnboardingView`；
  - 菜单里的「nsh 界面（实验）」开关默认关闭；
  - 等 Mac 实测两版效果一致，再在下一个版本删掉 SwiftUI 视图和这个开关，并把默认值改成 nsh。
- **不迁移**：菜单栏（NSMenu）和更新进度小窗（很少改）。
- **nsh 版本锁定在 0.8.1**：
  - 签名包里的字节码要求 nsh CLI 与 App 内的运行时版本一致；
  - 升级 nsh 时，要同时改 `bridge/Cargo.toml`、`tools/build-ui.sh`、两个 workflow 和 BUILD.md；
  - 旧运行时的 App 拒绝新字节码的包时，会退回自带界面，不会坏。
