# nsh 可行性探针记录（第 1 阶段）

重构方案：原生内核（Swift：AX、⌘Tab 的 CGEventTap、ScreenCaptureKit、更新器、NSPanel）+ nsh 界面（TSX）。
nsh 版本：**v0.8.1**（longbridge/nsh，Apache-2.0；0.9.0 计划冻结 API）。

## 结论一览

| # | 验证项 | 状态 | 依据 |
| --- | --- | --- | --- |
| 1 | `AppView` 嵌进现有 `SwitcherPanel`，透明背景 | 接口确认，**待 Mac 实测** | `nsh-platform-macos` 0.8.1 源码，见下文 |
| 1b | 面板保持 `.popUpMenu`、`.fullScreenAuxiliary`、非激活但可成为 key | **待 Mac 实测** | 窗口仍归 Swift 管，AppView 只是 contentView |
| 2 | 从 `.app` 外加载并校验签名包 | Linux 上签名、校验、拒绝篡改已验证；Mac 加载接口已确认 | 见下文 |
| 3 | 宿主 ↔ TSX 双向消息 | Linux 上已验证（参数、事件、post） | 见下文 |
| 4 | 缩略图：本地文件路径 | Linux 上已验证（绝对路径 + `capabilities.fs.read`）；正式只开放 `${dataDir}` | 见下文 |
| 5 | 玻璃三层（托盘 / 凝实芯 / 选中光晕） | **待 Mac 实测** | 文档：`glassTintColor` 在 macOS 26 映射到 `glassEffect`；`macos={{ backdrop }}` 是 `NSVisualEffectView` |
| 6 | ⌘Tab 到首帧延迟 ≤ SwiftUI 版 + 16ms | **待 Mac 实测** | — |
| 7 | Linux 上渲染并截图 | **已通过**：`tools/ui-snapshots.sh` 12 个场景 | 见下文 |

第 1、2、6 项任一不过，就停下来重新商量，不硬做。

## 已在 Linux 验证（Debian 13 aarch64，Xvfb）

环境：

```bash
sudo apt-get install -y libgtk-4-1 libwebkitgtk-6.0-4 gstreamer1.0-plugins-base fonts-noto-cjk
# nsh CLI：从 GitHub Release 下载 nsh-linux-arm64.tar.gz，核对 .sha256 后解到 ~/.nsh，链接 ~/.local/bin/nsh
nsh --version    # nsh 0.8.1 (98b97b1)
```

截图测试（`*.test.tsx`，从 `nsh/test` 引入）：

```bash
xvfb-run -a -s "-screen 0 1440x900x24" nsh test App.test.tsx --target linux
```

- `await app.screenshot("x.png")` 在 GTK 后端输出 PNG，我能直接打开查看。中文字体（Noto CJK）、圆角描边、本地图片都正常。
- 不加 `--target linux` 时是无头模式：没有像素，但跑得很快（约 10ms），适合跑逻辑断言。
- 宿主模拟：
  - `open("./App.tsx", { host: { params, handlers } })` 注入启动参数；
  - `await app.host.send("state", …)` 推送事件，TSX 端用 `host.on("state", …)` 接收；
  - TSX 端 `host.post("click", …)` 只有在 `handlers` 里声明了同名处理函数时，才会出现在 `app.host.posts()` 里。
- 沙箱：`nsh.json` 一旦声明 `capabilities`，就要同时列出：
  - `host`（例如 `["click", "hover"]`）
  - `windows: true`
  - `fs.read`：图片所在的根目录（缩略图缓存目录、测试 fixtures）

签名包流水线：

```bash
nsh keygen keys/root; nsh keygen keys/release
nsh certify --root keys/root.secret --key keys/release.pub --apps 'io.github.yinerx.suoying.*' --out keys/release.cert
nsh publish --key keys/release.secret --cert keys/release.cert -o ui.nshpkg ui
nsh verify --root keys/root.pub ui.nshpkg
```

- 合法包：校验通过。
- 改了 1 个字节：拒绝，报 `the signature does not verify`。
- 换一个根密钥：拒绝，报 `… not trusted`。

## macOS 嵌入接口（读 `nsh-platform-macos` / `nsh-engine` 0.8.1 源码确认，未编译）

- `AppView::new(mtm, AppOptions)` → `Rc<AppView>`；`view.view()` 是普通 `NSView`，可以加进任意容器。
  - `AppOptions.transparent = true` 时不画背景。嵌入模式下不改宿主窗口，宿主 NSPanel 自己保持 `isOpaque = false` / `.clear`，现状就是这样。
- `view.host()` → `nsh_engine::HostChannel`：
  - `set_params`：启动参数；
  - `send`：向 TSX 推事件；
  - `handle`：处理 TSX 的 call / post，**在引擎线程回调**，Swift 侧需要转回主线程。
  - 任何线程都能调用。
- 加载：
  - `view.load(Bundle::source(js).into())`；
  - 签名包用 `nsh_engine::verify_package(...)` → `accept_package(...)`（`TrustStore` 记录已接受的 build，防回滚），结果里带 `bundle` 和解出的 `assets` 路径；
  - `nsh_engine::updates::launch(shipped, resources, support_dir)` 自带「内置包 vs 更新目录里更新的签名包」的选择逻辑，可以直接复用。
- 宿主是 Rust，Swift 通过我们自己的 C ABI 调用（`bridge/` staticlib），nsh 没有现成的 Swift macOS 宿主。

## Mac 链路（已写好，未在 Mac 编译）

| 部分 | 位置 | Linux 上做到哪一步 |
| --- | --- | --- |
| Rust 桥接静态库 | `bridge/`（`suoying_ui.h` + module map → `import SuoyingUIBridge`） | 对 `aarch64-apple-darwin` 交叉 `cargo check` 通过（真实 nsh 0.8.1 依赖）；平台无关部分 4 项单测通过；**未链接** |
| Xcode 集成 | `project.yml` 两条 preBuildScripts、`bridge/build-for-xcode.sh` | 未运行（只能在 Mac 上） |
| Swift 宿主 | `App/Sources/UIHost/`、`SwitcherPanel` 按 `Preferences.uiEngine` 二选一 | 未编译（AppKit） |
| 协议与来源策略 | `SwitcherCore/SwitcherUIState.swift`、`UISource.swift` | Linux `swift test` 通过 |
| TSX 界面 | `ui/` | `nsh check` 通过；Linux 截图 12 场景通过 |

界面细节：

- 图片：宿主把缩略图写成 `Caches/io.github.yinerx.suoying/nsh/thumbs/<windowID>-<seq>.jpg`，图标写成 `icons/<pid>.png`，状态里传绝对路径；界面的 `capabilities.fs.read` 只开 `${dataDir}`（即这个目录）。截图测试里换成 data: URL（GTK 后端同样能显示），不需要放宽权限。
- 响应式：nsh 的 JSX 属性读到 signal 会自动更新，组件函数只跑一次（和 Solid 一样）。卡片只在窗口列表（id 序列）变化时重建，选中变化只改样式，过渡动画才连贯。
- 不能参与过渡的属性：`left` / `top`（光晕改用 `transform` 平移）；`maskImage` 不认 `calc()`（滚动渐隐用像素停靠点）。
- 根节点：界面 `mount(App)` 不声明 `<Window>`。源码（`nsh-core` `current_window`）表明纯根节点渲染进宿主的 surface；Linux 测试里正常，Mac 上嵌入时要确认没有「需要 `<Window>`」的报错。

## 待 Mac 实测（下一步）

按顺序做，前一步不过就先停下来贴日志。

1. **构建**：装 Rust 目标与 nsh 0.8.1（BUILD.md 第 1 节），`xcodegen generate`，构建 Debug。编译 / 链接报错直接贴回来（Swift 宿主与 Rust 桥接都没在 Mac 上编译过）。
2. **打开 nsh 界面**：菜单栏勾上「nsh 界面（实验，重启后生效）」，退出重开。
3. **切换面板逐项对照**：
   - **1 / 1b**：⌘Tab 出面板；背景透明（看得到托盘外的桌面）；全屏应用上也能弹出；面板出现时原前台应用不失焦；Esc / 方向键 / 悬停 / 点击都正常；Console 里没有「需要 `<Window>`」之类的报错。
   - **5**：托盘、凝实芯、选中光晕是不是 Liquid Glass；和 SwiftUI 版各截一张图（深 / 浅 × 玻璃 / 宣纸）。
   - **6**：`log stream --level debug --predicate 'subsystem == "io.github.yinerx.suoying" && category == "nsh"'`，看 `present` 的毫秒数；切回 SwiftUI 版主观对比。
4. **权限引导页**：菜单「权限与引导…」（或首次启动）打开引导窗：
   - 符号、App 图标、深浅色正确；
   - 窗口高度贴合内容，授权状态变化时跟着变；
   - 「请求授权」「打开系统设置」「重新启动」「完成」都能用，回车 = 完成。
5. **开发循环**：
   - 改 `ui/src/palette.ts` 里一个颜色，运行 `tools/install-ui-dev.sh`，运行中的 Debug 版应自动生效；
   - 系统设置里辅助功能 / 屏幕录制条目不变。
6. **第 2 项：签名包从 `.app` 外加载**：
   1. 运行 `tools/make-ui-keys.sh`，然后重新 `xcodegen generate` 并构建（根公钥进了 App）。
   2. 把 `ui/nsh.json` 的 `build` 临时改成 2，打包签名：
      ```bash
      nsh publish ui --key ~/.suoying-signing/ui/release.secret --cert ~/.suoying-signing/ui/release.cert -o /tmp/ui.nshpkg
      ```
   3. 放进安装目录：
      ```bash
      D=~/Library/Application\ Support/io.github.yinerx.suoying/ui
      mkdir -p "$D"
      cp /tmp/ui.nshpkg "$D/current.nshpkg"
      echo '{"version":"0.1.0","build":2}' > "$D/current.json"
      ```
   4. 删掉开发目录 `ui-dev/`，重启梭影。日志里应看到 `loaded from package` 与 `package accepted`。
   5. 再把 `current.nshpkg` 改坏一个字节、重启，应该退回自带界面（日志 `rolled back`）。
   6. 测完把 `nsh.json` 的 build 改回去。
