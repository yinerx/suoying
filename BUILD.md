# 梭影（Suoying）构建与测试说明

> **重要：这份代码是在 Linux 上写的，从未在 Mac 上编译或运行过。**
> 第一次在 Mac 上 `xcodebuild` 时出现编译错误是可能的，请按报错修正。
> 下面的命令按 Xcode 26 / XcodeGen 2.4x 的常规用法写成，同样没有在本机执行过。

## 1. 环境要求

| 项目 | 要求 |
| --- | --- |
| 系统 | macOS 26 或更新（你的 macOS 27 + MacBook Air M4 即可）。App 的最低系统是 macOS 26.0 |
| Xcode | Xcode 26 或更新（需要 macOS 26 SDK；Swift 6.x 编译器，工程以 Swift 5 语言模式编译） |
| XcodeGen | `brew install xcodegen` |
| 签名 | 自签名证书「Suoying Signing」（`tools/make-signing-cert.sh` 生成，见第 2 节）；以后要公证再换 Developer ID Application 证书 |
| Rust | rustup 的 stable 工具链 + 两个目标：`rustup target add aarch64-apple-darwin x86_64-apple-darwin`（构建 `bridge/`，nsh 界面的桥接静态库） |
| nsh CLI | **v0.8.1**，与 `bridge/Cargo.toml` 锁定的版本一致：从 [longbridge/nsh Releases](https://github.com/longbridge/nsh/releases/tag/v0.8.1) 下载 `nsh-macos-arm64.tar.gz` 与 `.sha256`，`shasum -a 256 -c` 核对后解到 `~/.nsh`，把 `~/.nsh/bin` 加进 PATH |

```bash
xcode-select -p                 # 确认指向 Xcode 26+
xcodebuild -version
xcodegen --version
cargo --version && rustup target list --installed   # 含 aarch64-apple-darwin / x86_64-apple-darwin
nsh --version                                        # nsh 0.8.1
```

## 2. 生成工程并构建

```bash
cd /path/to/app                 # 本仓库根目录
xcodegen generate               # 生成 Suoying.xcodeproj（已在 .gitignore 里，不入库）
```

### 固定签名身份：自签名证书「Suoying Signing」（默认）

辅助功能 / 屏幕录制权限（TCC）按代码签名的 **designated requirement** 记账：

- ad-hoc 签名（`codesign -s -`）的 requirement 是 `cdhash H"…"`，每次编译都变，系统认为是「另一个 App」，要重新授权；
- 用证书签名时 requirement 是 `identifier "io.github.yinerx.suoying" and certificate … = H"…"`，只要还是同一张证书，**重新编译、App 内更新后权限都保留**。

`project.yml` 默认用钥匙串里的「Suoying Signing」签名（Debug / Release、本机 / CI 一致）。第一次在这台 Mac 上构建前生成一次证书：

```bash
tools/make-signing-cert.sh      # 生成并信任证书（弹一次系统密码框），p12 与口令导出到 ~/.suoying-signing/
security find-identity -v -p codesigning | grep "Suoying Signing"   # 确认身份有效
```

然后照常构建：

```bash
xcodebuild -project Suoying.xcodeproj -scheme Suoying -configuration Debug \
  -derivedDataPath build build
open build/Build/Products/Debug/Suoying.app
codesign -d -r- build/Build/Products/Debug/Suoying.app   # designated requirement 里应有 certificate，而不是 cdhash
```

注意：
- 钥匙串里没有这张证书时 `xcodebuild` 会报 `No signing certificate "Suoying Signing" found`，先运行上面的脚本。
- 自签名证书没有 Team ID，所以 Hardened Runtime 保持关闭（`project.yml` 里 `ENABLE_HARDENED_RUNTIME: NO`）；否则 Library Validation 会在 `dyld` 阶段拒绝内嵌的 `SwitcherCore.framework`，App 启动即退。
- **从 ad-hoc 构建切换过来时需要最后一次重新授权**：在系统设置里把旧的「梭影 / Suoying」条目删掉（`−` 按钮），再按引导授权。之后再构建不用重新授权。
- 请备份 `~/.suoying-signing/`。换了证书，所有用户都要重新授权一次。
- 自签名证书不能公证。下载的发布版首次打开需在「系统设置 → 隐私与安全性」里允许；以后要公证时换 Developer ID 证书（第 5 节）。

### 临时 ad-hoc 签名（不推荐，只用于没有证书的机器）

```bash
xcodebuild -project Suoying.xcodeproj -scheme Suoying -configuration Debug \
  -derivedDataPath build CODE_SIGN_IDENTITY=- build
```

ad-hoc 签名每次编译后身份都会变，每次都要在系统设置里删掉旧条目再重新授权。

App 是菜单栏 App（`LSUIElement`），启动后没有 Dock 图标，只在菜单栏出现一个叠放窗口的图标。

### nsh 界面（实验，默认关闭）

切换面板正在改成 nsh（TSX）渲染：原生内核（AX、⌘Tab、截图、更新、NSPanel）不变，只把面板里的 SwiftUI 视图换成 `ui/` 工程。
两条预构建脚本会自动跑（`project.yml` 的 preBuildScripts）：

- **Build nsh UI bridge (Rust)**：`bridge/build-for-xcode.sh` 按 `$ARCHS` 编出 `bridge/target/xcode/libsuoying_ui_bridge.a` 和链接参数 `link-args.txt`，静态链进主程序（不新增 framework）。首次编译 nsh 依赖要几分钟，日志在 `bridge/target/xcode/cargo-<arch>.log`。
- **Bundle nsh UI (TSX)**：`tools/build-ui.sh` 把 `ui/` 打成 `Suoying.app/Contents/Resources/ui/`。缺 nsh CLI 时只告警、不打包，App 照常用 SwiftUI 界面。

打开方式：菜单栏「nsh 界面（实验，重启后生效）」勾上 → 退出重开。取消勾选即回到 SwiftUI 版。

界面来源的优先级（`UISourcePolicy`）：Debug 构建下的开发目录 → Application Support 里校验通过的签名包 → `.app` 内置。

**只改界面时的开发循环（不重新构建 App、不动授权、不用敲命令）**：

Debug 版梭影的菜单栏里有「界面开发」子菜单：

- **源码改动后自动重建**：默认打开。App 每秒检查一次仓库里的 `ui/` 源码（`App.tsx`、`nsh.json`、`src/`、`assets/`），有改动就调 `tools/build-ui.sh`，把界面重建到 `~/Library/Application Support/io.github.yinerx.suoying/ui-dev/`，面板随即换上。所以改完 TSX 保存，过一两秒再按 ⌘Tab 看就行；从 Linux 经 sshfs 写进来的改动也一样。
- **立即重建界面**：菜单打开时可以按 ⌘R。
- 子菜单第一行显示状态，例如「14:03:22 重建完成（1.8 秒），已换上」或「重建失败：……」。**查看构建日志**会打开完整输出，位置是 `~/Library/Logs/Suoying/ui-build.log`。
- **重启梭影**：打开「nsh 界面」开关后要重启才生效，可以直接点这里。

仓库位置取自编译时的源文件路径，所以 Debug 版要在构建它的那台 Mac 上运行。构建依赖 nsh CLI（第 1 节）。

不想开 App 时也可以手动运行 `tools/install-ui-dev.sh`，效果相同。Release 版不读开发目录，删掉 `ui-dev/` 就回到内置界面。

**延迟与错误日志**（每次推送到画出的耗时，`present` 是面板出现的首帧，`update` 是之后的刷新）：

```bash
log stream --level debug --predicate 'subsystem == "io.github.yinerx.suoying" && category == "nsh"'
```

权限引导窗也跟着这个开关：开着 nsh 时引导页由 `ui/` 的 onboarding 页渲染（`NshOnboardingHost`），SF Symbols 与 App 图标由宿主画成 PNG 传给界面；窗口高度跟内容走，回车等同「完成」。nsh 加载失败时自动退回 SwiftUI 版。

**Linux 上看界面截图**（不需要 Mac）：`tools/ui-snapshots.sh` 用 SwitcherCore 现算切换面板 12 个场景（深 / 浅 × 玻璃 / 宣纸、1 / 8 / 30 扇窗、空、同应用、增强对比度、减少透明度、无缩略图）与权限引导页 6 个场景（未授权 / 部分 / 全部、深浅色、增强对比度）的状态，在 Xvfb 下渲染到 `ui/.snapshots/*.png`；另跑一组无头交互测试（引导页按钮回传的消息、内容高度）。GTK 后端画不出 Liquid Glass，玻璃用半透明底近似，玻璃质感以 Mac 实机为准。

## 3. 单元测试

纯逻辑在 `SwitcherCore`（只依赖 Foundation 与 Swift 标准库），两种跑法：

```bash
# A. SwiftPM（不需要 XcodeGen）
swift test

# B. Xcode 工程里的单测 bundle
xcodebuild test -project Suoying.xcodeproj -scheme Suoying -destination 'platform=macOS'
```

覆盖内容：
- `WindowFilterTests`：自身 App、非普通 App、非 AXWindow、subrole、零尺寸 / 过窄、无标题小窗（幽灵窗口）、layer ≠ 0、透明、隐藏应用（开关）、最小化（开关）、其他 Space（CG 不在屏幕上）、匹配不到 CG 时保留、同应用过滤、标题回退。
- `WindowMatcherTests`：按 pid + 位置配对、容差、标题打破平局、一对一、没有标题仍可配对。
- `WindowOrderingTests`：无 MRU 时按 z-order、MRU 优先、最小化排最后、稳定排序、MRU 容量 / 去重 / 清理、配对→过滤→排序整条链路。
- `SelectionNavigatorTests`：初始选中、前后循环、空列表、单项、越界、列表刷新后保持选中；缩略图尺寸。
- `PanelAppearanceTests`：默认风格为液态玻璃、存储值往返与非法值回退、风格 → 背景映射、液态玻璃默认用选中光晕（不抬起、不放大）、宣纸默认变淡 / 缩小 / 抬起 / 选中放大 1.02 / 2pt 描边、光晕只跟随面板风格、「减少透明度」与「增强对比度」停止变淡改降饱和并加粗描边（2.4 / 1.5pt）、「减少动态效果」去掉缩放与抬起、三项同时开启、已收起窗口缩略图降饱和。
- `PanelGeometryTests`：空面板与卡片面板尺寸、四周透明边、多行换行与末行居中、窄屏减列、超高时纵向滚动、极窄屏幕不出负值；方案 C 实际尺寸（卡片 168 = 138 + 8 + 18 + 4、网格外固定高度 90、1440 宽屏 5 列、1280 宽屏 4 列、单卡最小内容宽 420、30 扇窗口时纵向滚动）。
- `SwitcherStateMachineTests`：快速点按不显示面板直接切换、热键晚到（⌘ 已松开）、延迟显示只触发一次、Esc 后松开不切换、Enter 确认、空列表、单项、空闲时事件无效、列表刷新时夹紧选中、多行上下切行；鼠标悬停（合法项选中、已选中不重复发射、越界 / 空闲 / 空列表忽略、悬停后松开提交悬停项、悬停后键盘继续移动）、鼠标点击（立即 dismiss + commit、点当前项也提交、越界不结束会话、点击后松开 ⌘ 不再切换、列表缩短后按新范围判断）。
- `KeyEventRouterTests`：`⌘Tab` / `⌘⇧Tab` / `` ⌘` `` 触发与同应用开关、排除含 `⌃` / `⌥` 的组合键、会话中未绑定 `⌘ + 键`（如 `⌘Q` / `⌘W` / `⌘H`）全拦截、方向键 / 确认 / 取消与自动连发、`flagsChanged` 永不吞掉、`keyUp` 配对与丢 `keyUp` 后残留记录清理、会话代数隔离。
- `SwitcherChromeTests`：只有 `⌘Tab` 在聚焦栏附带模式说明，同应用模式只显示应用名。
- `PointerInteractionTests`：悬停防误触（面板出现前不采纳、静止指针不抢初始选中、细微抖动不解锁、真实移动解锁、解锁后指针不动时卡片从下面滑过也不采纳、重新上锁与会话结束关闭）；滚动边缘渐隐（内容放得下不渐隐、顶 / 中 / 底三种位置、回弹按到边处理）。
- `UpdateManifestTests`：`latest.json` 完整解析、忽略多余字段、容忍数字字符串 `versionCode`、缺字段 / null / 类型错 / 负数、空 `downloadUrl` / 非 https / 缺少主机名、非法 JSON、可选字段容错。
- `UpdatePolicyTests`：`versionCode` 整数比较（`versionName` 不参与）、`CFBundleVersion` 解析、HTTP 状态码分类、可重试回退判定、双源均失败时的错误择优、启动必查与 6 小时频率、时钟回拨、自动提示去重、SHA-256 校验、User-Agent 非空与默认端点。
- `UpdateCheckerTests`：主源成功不触发备用、所有请求携带 `User-Agent` / `Accept`、网络错误 / 403 / 429 / 5xx 触发备用读取 `latest.json` 附件、404 / 非法 JSON 不触发备用、双源限流、无清单附件报无法判断、全离线（全部使用 `FakeFetcher`，不发真实网络请求）。
- `GitHubReleaseTests`：从备用 API 的 `assets` 精确匹配 `latest.json`、缺附件不按 `tag_name` 猜版本、非 https / 空地址报错、畸形 JSON。
- `CodeSignatureVerdictTests`：同身份通过、自签名证书（无 Team ID）同证书通过；当前为 ad-hoc / 未签名判为「无法校验」；候选未签名 / ad-hoc / Bundle ID 不同 / Team ID 不同（当前有 Team 而候选没有也算）/ 未满足 designated requirement（含自签名换证书）均拒绝；无法校验时不触发 requirement 求值。
- `SwitcherUIStateTests` / `SwitcherUIMessageTests` / `UISourcePolicyTests`：nsh 界面协议（状态 JSON 字段、选中夹紧、外观与尺寸映射、文案）、界面回传消息解析（只收非负整数）、界面来源优先级（开发目录只在 Debug 生效；签名包只有比自带界面新才用）。
- `UIPackageReleaseParsingTests` / `UIPackageUpdatePolicyTests` / `UIPackageVersionTests`：`latest.json` 的 `ui` 段（CI 写出的形状、`minHostApi` 缺省、哈希大小写、任何字段不对都忽略且不影响 App 更新）、只换界面的决策（比已装和自带都新、App 新版优先、宿主协议不够、回滚过的 build 不再装）。
- `OnboardingUIStateTests` / `OnboardingUIMessageTests`：nsh 权限引导页的状态 JSON 与回传消息（权限种类、内容高度范围）。
- `UpdateInstallerTests`：自动替换决策（签名一致或 ad-hoc 无法校验均允许、签名不一致拒绝、Bundle ID 不一致或缺失拒绝、目录不可写退回访达手动安装）与替换脚本生成（含单引号及特殊字符路径的 shell 转义、等待 PID、备份与失败回滚、清除 quarantine 与重新打开）。

> `SwitcherCore` 只依赖标准库，`swift test` 也能在 Linux 的 Swift 工具链上跑（nsh 重构分支用 Swift 6.4.3 / Debian aarch64 跑过全部 253 项）。App 本体（AppKit / SwiftUI）只能在 Mac 上用 Xcode 编译。

## 4. 权限（首次运行必做）

首次启动会弹出「梭影 · 权限」引导窗口，也可以从菜单栏图标 → 「权限与引导…」打开。

1. **辅助功能**（必需）：系统设置 → 隐私与安全性 → 辅助功能 → 打开「梭影 / Suoying」。
   用途：读窗口列表、标题、最小化状态；把选中窗口提到最前；拦截 `⌘Tab` / `` ⌘` `` 等全局按键、监听 `⌘` 的松开。
2. **屏幕录制**（可选，但没有它就没有缩略图）：系统设置 → 隐私与安全性 → 屏幕与系统音频录制 → 打开「梭影」。
   用途：仅用 ScreenCaptureKit 在本机生成缩略图。未授权时卡片显示应用图标。

**重新启动的坑**：在系统设置里勾选后，`CGPreflightScreenCaptureAccess()` 在 App 重启前往往仍返回「未授权」，缩略图也出不来。请点引导窗口里的「重新启动梭影」，或退出后重新打开。辅助功能一般即时生效，但如果热键能呼出面板却列表为空，也重启一次。

macOS 15 起，屏幕录制权限会周期性（约每月）再次弹窗确认；macOS 26/27 上的具体频率未核实。被拒绝时 App 只是退回图标，不会崩溃。

调试时清空权限重新走引导：

```bash
tccutil reset Accessibility io.github.yinerx.suoying
tccutil reset ScreenCapture io.github.yinerx.suoying
```

Info.plist 里写了 `NSScreenCaptureUsageDescription` / `NSAccessibilityUsageDescription` 说明文字，但这两个权限的系统弹窗是否会显示自定义文字**未核实**（多半不会）。真正向用户解释用途的是 App 自己的引导窗口。

## 5. Developer ID 签名与公证（以后发布时做，本次未执行）

目前用自签名证书「Suoying Signing」发版（第 2 节、6.1 节），不能公证。以后有 Apple Developer 账号时按本节换成 Developer ID + 公证；**换证书会让所有用户最后再重新授权一次**，此后 Developer ID 版本之间保持授权。

本 App 不上 App Store（方案 4.3），走 Developer ID + 公证：

- 非沙盒（`App/Suoying.entitlements` 里 `app-sandbox = false`）。理由：沙盒 App 无法用辅助功能控制其他 App 的窗口；后续 V1 计划的私有 API 也与沙盒不兼容。
- 开启 Hardened Runtime（公证必需，届时把 `project.yml` 里的 `ENABLE_HARDENED_RUNTIME` 改回 `YES`），不需要任何运行时例外。

步骤：

```bash
# 0. 准备：钥匙串里有「Developer ID Application: 你的名字 (TEAMID)」证书；
#    把 distribution/ExportOptions.plist 里的 YOUR_TEAM_ID 换成你的 Team ID。

# 1. 归档
xcodebuild -project Suoying.xcodeproj -scheme Suoying -configuration Release \
  -archivePath build/Suoying.xcarchive DEVELOPMENT_TEAM=你的TeamID archive

# 2. 以 Developer ID 导出
xcodebuild -exportArchive -archivePath build/Suoying.xcarchive \
  -exportOptionsPlist distribution/ExportOptions.plist -exportPath dist

# 3. 检查签名、Hardened Runtime、entitlements
codesign --verify --deep --strict --verbose=2 dist/Suoying.app
codesign -dv --verbose=4 dist/Suoying.app 2>&1 | grep -E 'Authority|flags|TeamIdentifier'
codesign -d --entitlements - dist/Suoying.app

# 4. 打包并提交公证（App 专用密码或 API Key，先存一次凭据）
xcrun notarytool store-credentials suoying-notary \
  --apple-id 你的AppleID --team-id 你的TeamID --password App专用密码
ditto -c -k --keepParent dist/Suoying.app dist/Suoying.zip
xcrun notarytool submit dist/Suoying.zip --keychain-profile suoying-notary --wait

# 5. 装订票据并验证
xcrun stapler staple dist/Suoying.app
spctl -a -vvv -t exec dist/Suoying.app
```

失败时用 `xcrun notarytool log <submission-id> --keychain-profile suoying-notary` 看原因。分发 DMG 的话，对 DMG 也要签名、公证、staple。

## 6. 发版与 App 内检查更新

### 6.1 自动发版步骤（GitHub Actions）

App 内检查更新不引入 Sparkle 等第三方依赖，而是依赖 GitHub Release 上固定命名的两个附件：`Suoying.zip` 与 `latest.json`。

发版步骤：

1. 在 `project.yml` 更新 `Suoying` 目标的版本号：
   - `MARKETING_VERSION`（对应 `CFBundleShortVersionString` / `versionName`，例如 `"0.0.2"`）
   - `CURRENT_PROJECT_VERSION`（对应 `CFBundleVersion` / `versionCode`，**严格递增的非负整数**，例如 `"2"`）
2. 提交变更并合入 `main`（分支与 PR 只执行构建与测试，不会发版）。
3. 打与 `MARKETING_VERSION` 一致的 tag（支持 `0.0.2` 或 `v0.0.2`）并推送：
   ```bash
   git tag 0.0.2
   git push origin 0.0.2
   ```
4. `.github/workflows/build.yml` 自动运行：
   - `build` job（`permissions: contents: read`，`macos-26`）：`xcodegen generate` → `swift test` → `xcodebuild test` → Release 构建 → `ditto` 打包 `dist/Suoying.zip`，并从构建出的 `Suoying.app/Contents/Info.plist` 读取 `versionName`、`versionCode`、`minimumSystemVersion` 与 ZIP 的 SHA-256。
   - `release` job（仅在 `push` 且 `refs/tags/` 时触发，通过 `RELEASE_REPO_TOKEN` 发布到公开分发仓库 `yinerx/suoying-release`）：
     1. 校验 `versionCode` 为非负整数，且去掉可选前缀 `v` 后的 tag 名与 `Info.plist` 的 `versionName` 一致（不一致时直接失败，防止把错误版本号写入 `latest.json`；该校验不影响分支 / PR 构建）。
     2. 用 `git log` 提取自上一个 tag 以来的提交标题作为 `changelog`，并用 `jq` 生成 `dist/latest.json`（自动转义引号与换行）。
     3. 用 `gh release create --repo yinerx/suoying-release --target main` 创建 Release，挂载固定文件名的 `dist/Suoying.zip` 与 `dist/latest.json`。

> **跨仓库发布 Token**：App Release 与 UI 热更新包统一发布到公开分发仓库 `yinerx/suoying-release`，需在主仓库 secrets 配置 `RELEASE_REPO_TOKEN`（Fine-grained PAT，仅授予 `yinerx/suoying-release` 的 `Contents: Read and write` 权限）。

> **签名**：CI 用与本机相同的自签名证书「Suoying Signing」签名，每个版本签名身份一致：用户更新后系统权限保留，App 内更新会严格比对签名身份。证书通过 GitHub secrets 提供（仓库里不提交任何证书或密钥）：
>
> | Secret | 内容 |
> | --- | --- |
> | `SUOYING_SIGNING_P12` | `base64 -i ~/.suoying-signing/suoying-signing.p12` 的输出 |
> | `SUOYING_SIGNING_P12_PASSWORD` | `~/.suoying-signing/p12-password.txt` 的内容 |
>
> 推 tag 时缺少这两个 secrets，`build` job 直接失败，不会发出签名身份不一致的版本；main / PR / 手动触发缺 secrets 时退回 ad-hoc，产物名带 `-adhoc` 后缀，只作构建自检。打包步骤会检查 designated requirement 绑定了证书（`certificate leaf/root = H"…"`）。
>
> 从 0.0.7 及更早的 ad-hoc 版本升级时，旧版无法比对签名身份，会直接自动替换；替换后需要最后一次重新授权。

### 6.2 `latest.json` 格式与示例

必填字段：`versionCode`（整数；App 容忍数字字符串）、`versionName`（非空字符串）、`changelog`（字符串，可为空）、`downloadUrl`（非空 `https://` 地址）。
可选字段：`sha256`（ZIP 的十六进制 SHA-256）、`minimumSystemVersion`、`publishedAt`（UTC ISO-8601）。多余字段会被忽略。

```json
{
  "versionCode": 2,
  "versionName": "0.0.2",
  "changelog": "- 新增 App 内检查更新（菜单栏入口、自动检查与签名校验）\n- 修复部分边界问题",
  "downloadUrl": "https://github.com/yinerx/suoying-release/releases/download/0.0.2/Suoying.zip",
  "sha256": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  "minimumSystemVersion": "26.0",
  "publishedAt": "2026-12-03T02:30:00Z"
}
```

### 6.3 App 内检查更新的行为

- **菜单入口**：菜单栏 → 「检查更新…」（手动检查）与「自动检查更新」开关（默认开启，存在 UserDefaults 的 `automaticallyCheckForUpdates`）。
- **自动检查**：开关开启时，每次启动后延迟约 30 秒检查一次，不看上次检查的时间，所以重启就会查。之后每小时判断一次，距上次成功检查满 6 小时（或从未成功过）再发起请求。失败不记检查时间，约一小时后重试；失败静默不弹窗；同一 `versionCode` 提示过一次后记录到 `dismissedUpdateVersionCode`，自动检查不再重复弹窗，手动「检查更新…」仍会正常提示。
- **网络来源与回退**：
  1. 主源：`https://github.com/yinerx/suoying-release/releases/latest/download/latest.json`（普通文件下载，`URLSession` 自动跟随 302 跳转）。
  2. 仅当主源遇到可重试错误（网络不通 / 超时、HTTP 403 / 429、5xx）时，回退请求 `https://api.github.com/repos/yinerx/suoying-release/releases/latest`，从 `assets` 中精确查找名为 `latest.json` 的附件并下载其 `browser_download_url`（绝不拿 `tag_name` / `name` 比版本；若无该附件则提示无法判断）。404 与 JSON 格式错误不回退。
  3. 遇到 HTTP 403 / 429 时给出可读中文提示（建议换个网络或稍后再试），不只显示状态码。
  4. 所有请求均携带非空 `User-Agent: Suoying/<versionName> (macOS)`；超时 15 秒。
- **版本判断与下载**：严格只比较 `versionCode` 整数（`versionName` 不参与比较）；下载严格使用 `latest.json` 中的 `downloadUrl`（强制 `https`），不自行拼接地址。
- **校验与安装**：下载到 `~/Library/Caches/io.github.yinerx.suoying/Updates/<versionCode>/`，校验可选 SHA-256，使用 `/usr/bin/ditto` 解压，核对解压出的 `Info.plist` 中 `CFBundleVersion` 与 `versionCode` 一致、且 `CFBundleIdentifier` 与当前 App 一致，再使用 `Security.framework` 公开 API（`SecCodeCopySelf`、`SecStaticCodeCreateWithPath`、`SecCodeCopySigningInformation`、`SecCodeCopyDesignatedRequirement`、`SecStaticCodeCheckValidity`）比对签名：
  - **校验通过或仅因当前运行的是 ad-hoc / 未签名构建而无法比对签名身份**（证书签名的版本之间一律严格比对：当前版本有 Team ID 时要求 Team 相同；自签名证书没有 Team ID，由 designated requirement 绑定的证书把关）：在工作目录生成独立的 bash 安装脚本并通过 `nohup` 脱离当前进程运行，退出当前 App 后等待进程结束，将当前运行路径的 App 暂存为 `.old`、用 `/usr/bin/ditto` 拷贝新版到原路径（失败时把 `.old` 移回恢复）、成功后删除 `.old` 并执行 `/usr/bin/xattr -dr com.apple.quarantine`，最后用 `/usr/bin/open` 重新打开并清理临时工作目录。替换目标始终是当前运行 App 的实际路径（`Bundle.main.bundleURL`），不写死 `/Applications`。
  - **签名不一致或应用标识不一致**：拒绝安装，自动删除下载的临时目录并弹窗提示原因。
  - **目标所在目录不可写或启动替换脚本失败**：不崩溃，保留已解压的新版，退回访达手动安装弹窗（「无法自动替换，请手动安装」，提供「在访达中显示并退出」与「仅在访达中显示」）。

### 6.4 只更新界面（nsh 签名界面包，不换 App、不重新授权）

切换面板用 nsh 界面时，界面可以单独发布：已安装的梭影在检查更新时静默下载、校验后热重载，不弹窗、不重启，系统授权不受影响。

**一次性准备**（需要 nsh CLI 0.8.1）：

```bash
tools/make-ui-keys.sh
```

- 在 `~/.suoying-signing/ui/` 生成根密钥与发布密钥，以及只允许签 `io.github.yinerx.suoying.ui` 的发布证书（3 年；到期前 `tools/make-ui-keys.sh --renew`）。**`root.secret` 请离线备份**，丢失就只能换根公钥、发新 App。
- 根公钥复制到 `App/Resources/ui-root.pub`：App 只信任它签过的界面包。公钥不是秘密，可以提交；不提交的话把同样的内容填进仓库变量 `SUOYING_UI_ROOT_PUB`，CI 构建时补上。没有根公钥的构建不加载单独发布的界面包，只用自带界面。
- 按脚本提示添加 secrets `SUOYING_UI_RELEASE_SECRET`、`SUOYING_UI_RELEASE_CERT`。

**发布一版界面**（在网页上点按钮即可）：

1. 界面改动已经合进 `main`，并推到 GitHub。
2. 打开 GitHub 仓库 → **Actions** → **UI Release** → **Run workflow**，分支选 `main`。版本号可以留空（沿用 `ui/nsh.json` 的 `version`），也可以填一个新的，例如 `0.2.0`。点运行。
3. `.github/workflows/ui-release.yml` 自动：
   - 把 `ui/nsh.json` 的 `build` 加一，取它和已有 `ui-*` tag 中较大的那个再加一；提交到 `main`，并打 tag `ui-<build>`；
   - 核对 tag 与 `build` 一致，`nsh publish` 签名打包，并用根公钥 `nsh verify` 验一遍；
   - 在公开分发仓库 `yinerx/suoying-release` 建一个**不标为 latest** 的 Release `ui-<build>`，挂上 `Suoying-UI.nshpkg`；
   - 在 `yinerx/suoying-release` 当前最新 App Release 的 `latest.json` 里写入 `ui` 段（`version`、`build`、`minHostApi`、`downloadUrl`、`sha256`）。

也可以照旧手动发：改好 `build` 并提交，然后推 tag `ui-<build>`。如果 `main` 开了分支保护、禁止 Actions 直接推送，就只能手动发。

改了宿主协议（`ui/src/protocol.ts` 的 `PROTOCOL_VERSION` 与 `SwitcherUIState.protocolVersion`）的界面需要新 App，按 6.1 正常发 App 版本，不要走这里。

**App 里的行为**（`UIPackageUpdater`、`UIPackageStore`，策略在 `UIPackageUpdatePolicy`）：

- 只在菜单里开着 nsh 界面时才更新；有 App 新版时让位给 App 更新。
- 界面包的 `build` 要比已安装的、也比 App 自带的（`Resources/ui/build.json`）新；`minHostApi` 不超过宿主协议版本；装坏回滚过的 build 不再自动装。
- 每次启动都会检查（见 6.3「自动检查」），所以重启就能拿到新界面。手动「检查更新…」时，如果 App 已是最新，会等界面包下载换上后再弹提示。提示里会写「界面已更新到 …」、「界面 … 也是最新的」或失败原因。
- 菜单顶部第二行显示面板正在用的界面版本和来源，例如「界面 0.2.0（build 3）· 已单独更新」。
- 下载 → 核对 sha256 → nsh 签名校验（内置根公钥、证书、吊销、防回滚）→ 原子换上，旧版留作 `previous.nshpkg` → 面板收起时热重载。
- 新包要在 10 秒内画出首帧才记下它的 build；加载失败或超时就换回上一版（没有上一版就退回自带界面），这个 build 记为已拒绝。
- App 更新后，自带界面不比已安装的界面包旧时，以自带界面为准。

## 7. 手动测试清单（MVP）

准备：开 3 个以上 App，其中一个 App 开 2 扇窗口；最小化 1 扇；隐藏 1 个 App（⌘H）；另建一个桌面（Space）放 1 扇窗口。

**启动与权限**
- [ ] 首次启动弹出引导窗口：标题栏透明、宣纸底色一直铺到顶（没有拼缝），左上角是红绿灯按钮、标题区有应用图标；两项都是琥珀色「待授权」标，各自在一张轻描边圆角卡片里。
- [ ] 点「请求授权」→ 系统弹窗 / 系统设置；勾选后引导里辅助功能 1 秒内变玉色对勾 +「已授权」，该卡片的按钮收起。
- [ ] 授权屏幕录制后点「重新启动梭影」，App 重启，状态变「已授权」。
- [ ] 两项都授权后底部显示「一切就绪，现在按住 ⌘ 再按 Tab 试试看」，不再显示重启提示与按钮。
- [ ] 关掉引导窗后权限轮询停止（例如在 Instruments / 活动监视器里看梭影空闲时 CPU 唤醒不再每秒一次）；再次从菜单打开时立即刷新状态并恢复轮询。
- [ ] 无辅助功能权限时按 `⌘Tab` 仍走系统原生切换器；在系统设置勾选辅助功能后无需重启即可自动接管 `⌘Tab`（若系统未即时生效则点重启）。
- [ ] 菜单栏图标是「叠窗 + 斜穿织梭」单色模板图，浅色 / 深色菜单栏下都清晰。
- [ ] 菜单顶部是「梭影 <版本> · ⌘Tab 呼出」，下面依次是行为与风格、权限与更新、退出三组；热键监听异常时顶部仍有告警行。
- [ ] 缺少任一权限时打开菜单，显示「权限与引导…（待授权）」；授权后再打开菜单恢复为「权限与引导…」。「退出梭影」可退出。

**呼出与列表**
- [ ] 按住 `⌘` 按一下 `Tab`：约 0.1 秒后出现面板，位于鼠标所在屏幕中央，前台 App 没有失去激活状态（标题栏不变灰），系统原生 `⌘Tab` 面板不弹出。
- [ ] 列表只有当前桌面的窗口；另一个桌面上的那扇窗口**不出现**。
- [ ] 最小化的窗口出现在末尾：缩略图降饱和、右上角有「已收起」暗胶囊微标；选中它时顶部聚焦栏标题后也有「已收起」小标。菜单关掉「包含已最小化的窗口」后不再出现。
- [ ] 隐藏的 App 默认出现；菜单关掉「包含已隐藏应用的窗口」后不再出现。
- [ ] 梭影自己的窗口（引导窗口）不出现；菜单栏、Dock、桌面、浮动小面板等不出现。
- [ ] 有屏幕录制权限时显示缩略图（缩略图**内部**左下角是带暗衬底的小应用图标，不溢出卡片）；截图到达时从大图标淡入而不是闪跳；没权限时显示居中的应用大图标。
- [ ] 卡片下方只有单行窗口标题（长标题中间省略），没有应用名；应用名在顶部聚焦栏第二行。
- [ ] 第一项是当前窗口，初始选中第二项；顶部聚焦栏显示它的完整标题、「应用名 · 当前桌面全部窗口」；右上角没有序号牌，面板底部没有操作说明。
- [ ] 当前桌面没有可切换的窗口：显示「朱砂小竖线 + 当前桌面没有可切换的窗口」，提示为「松开 ⌘ 或按 Esc 作罢」。

**导航与确认**
- [ ] 按住 `⌘` 连按 `Tab`：选中项右移，到末尾后回到第一项；选中项在可见区域内（窗口很多时自动滚动）。
- [ ] `⌘⇧Tab`、`⌘←`：左移，到头后跳到末尾。`⌘→`：右移。
- [ ] 会话中按方向键或 `Q` / `W` / `H` 等其他键，前台 App 不受影响（按键被全部拦截吞掉，不会误退或关闭前台窗口）。
- [ ] 松开 `⌘`：面板消失，选中窗口到最前并获得键盘焦点（直接打字能输入进去）。
- [ ] 选中最小化窗口后松开：窗口还原并聚焦。
- [ ] 选中已隐藏 App 的窗口：App 取消隐藏并聚焦该窗口。
- [ ] `⌘Esc`：面板消失，焦点不变；之后松开 `⌘` 不会切换。
- [ ] `⌘↩`：立即确认。
- [ ] 快速点按 `⌘Tab`（不到 0.1 秒就松开）：不闪面板，直接切到上一个窗口；再点一次切回来（MRU）。
- [ ] 同一 App 两扇窗口之间切换：用 `⌘Tab` 能精确到窗口，而不是只激活 App。
- [ ] `` ⌘` ``：只列前台 App 的窗口，聚焦栏第二行只显示应用名，不附带模式说明；菜单关掉该开关后 `` ⌘` `` 恢复系统原生同应用切窗。
- [ ] 窗口只有一行时底部提示的方向键是 `← →`；超过一行时变为 `↑ ↓ ← →`，`⌘↑` / `⌘↓` 能上下切行。

**鼠标**
- [ ] 鼠标停在屏幕中央不动，按 `⌘Tab`：面板出现后初始选中项仍是第二项，没有被指针下的卡片抢走。
- [ ] 按住 `⌘` 移动鼠标：指到哪张卡片就选中哪张；松开 `⌘` 切到该窗口。
- [ ] 按住 `⌘` 点击任意卡片：立即切过去，面板收起；之后松开 `⌘` 不会再切一次。
- [ ] 窗口多到纵向滚动时：鼠标停在网格上不动，只用 `Tab` / 方向键挑选，网格滚动后选中项不会被指针下滑过的卡片改写；用鼠标悬停改写选中项时网格不自动滚动。
- [ ] 面板仍不抢前台 App 激活状态（点击卡片不会让梭影变成前台 App）。

**面板风格与无障碍（方案 C「画卷朱批」· 液态玻璃「凝露」）**
- [ ] 全新安装（或 `defaults delete io.github.yinerx.suoying panelStyle`）后呼出：是液态玻璃风格，菜单「面板风格」里「液态玻璃」打勾。
- [ ] 玻璃风格只有托盘和选中光晕是玻璃；聚焦栏、卡片标题都不各自套玻璃胶囊；缩略图清晰、不被折射。
- [ ] **折光边**：托盘边缘一圈能看到背后内容被弯折、挤进来（把面板移到代码窗口 / 条纹壁纸边上最明显），顶边有系统镜面高光；整体不再像一块均匀的半透明磨砂板。
- [ ] **凝实芯**：托盘中间偏实，背后是代码 / 白底网页 / 花哨壁纸时，聚焦栏标题、卡片标题都清楚；芯的边缘柔和羽化，看不到硬边。浅色是暖白、深色是中性墨（不偏蓝）。系统设置里切换外观后再次呼出即随之变化。
- [ ] **选中光晕**：选中卡片（缩略图 + 标题）底下垫一块高透圆角玻璃，四周离卡片约 8pt，不压到相邻卡片；**选中卡片的缩略图、角标与标题完整清晰，没有被玻璃盖住、蒙白或折射**；按住 ⌘ 连按 Tab 时光晕滑到下一张卡片；鼠标悬停改选时同样滑动。首末行、滚动网格里光晕不被裁出硬边（若被滚动渐隐蒙版切掉或呈现发灰的非激活外观，记下截图）。
- [ ] 选中卡片：玻璃风格缩略图不抬起、无朱砂描边，宣纸风格缩略图抬起、略放大、2pt 朱砂描边 + 柔和朱砂阴影；卡片底部没有朱砂短横；选中标题加粗，浅色与未选中标题同色、深色为纯白。
- [ ] 呼出时托盘 materialize 出现；松开 ⌘ 时消失，切换不被拖慢。
- [ ] 玻璃是激活外观（不发灰）；同时检查 key 窗口的副作用：呼出时前台 App 标题栏是否变灰、`⌘Esc` 取消后原窗口能否直接打字、会话中按其他键不出提示音也不会打进别的 App。副作用不可接受时把 `SwitcherPanel.becomesKeyWindow` 改为 `false`。
- [ ] 窗口多到纵向滚动时：滚到最顶时顶边不渐隐、底边渐隐；中间两边都渐隐；滚到最底时只有顶边渐隐；首末行选中卡片的朱砂描边（宣纸）/ 玻璃光晕不被蒙版吃掉。
- [ ] macOS 27 系统设置里的 Liquid Glass 透明度滑块：拖到最透明和最着色两端，聚焦栏标题、卡片标题都能看清。
- [ ] 菜单切到「宣纸」：下次呼出是不透明纸色底子 + 投影；未选中的白底窗口缩略图有极轻的贴边投影，不与米白纸面融边；选中缩略图抬起 + 朱砂描边。切回「液态玻璃」同理。退出重开后选择保留。
- [ ] 打开「减少透明度」：玻璃变磨砂（系统行为），宣纸不变；未选中缩略图不再半透明，改为降饱和；描边变粗；角标与「已收起」衬底更实。
- [ ] 打开「增强对比度」：托盘与选中光晕多一道 1.5pt 描边、凝实芯更实；缩略图描边变深变粗（宣纸选中 2.4pt 实色朱砂），未选中卡片不变淡（降饱和），次级文字加深。
- [ ] 打开「减少动态效果」：卡片不放大、不抬起，选中光晕直接跳到新卡片，选中态即时切换、无弹性，托盘不 materialize、只有短暂淡入淡出，缩略图到达时直接替换。
- [ ] 三项同时打开：上述回退同时生效，界面可读。
- [ ] VoiceOver：卡片读出「标题, 应用名(, 已收起)」并带按钮 / 已选中特征，可用 VO 动作切换。
- [ ] 面板仍不抢前台激活、出现在鼠标所在屏中央，自动滚动正常。

**鲁棒性**
- [ ] 面板显示时新开 / 关闭一扇窗口，列表刷新且选中项不乱跳。
- [ ] 某个 App 无响应（转圈）时呼出：面板仍能出现（AX 超时 0.25 秒）。
- [ ] 全屏 App 的桌面里呼出：面板出现在全屏 App 之上。
- [ ] 浏览器全屏播放视频后切到另一个桌面的应用，再按 `⌘Tab`：列表里有浏览器的全屏窗口，且排在最近使用的位置；选中后切回全屏 Space。刘海屏与外接显示器上各试一次；Chrome 与 Safari 的网页全屏视频、开 / 关屏幕录制权限、开 / 关「全屏时显示菜单栏」各试一次；先选一扇普通窗口、立刻再呼出选全屏窗口，焦点不被抢回。
- [ ] 外接显示器：面板出现在鼠标所在屏。
- [ ] 连开 50 扇窗口，反复呼出 200 次，在「活动监视器」里看梭影和 WindowServer 的内存是否稳定（方案 2.3 的压测）。
- [ ] 退出梭影后，系统原生 `⌘Tab` 立即恢复正常；焦点在密码框（Secure Input）时按 `⌘Tab` 自然回退到原生切换器。

**检查更新**
- [ ] 全新启动（或清除偏好 `defaults delete io.github.yinerx.suoying automaticallyCheckForUpdates lastUpdateCheck dismissedUpdateVersionCode`）后，菜单栏出现「检查更新…」和「自动检查更新」（默认打勾）。
- [ ] 点击「自动检查更新」可切换开关状态，退出重开后保持原状态。
- [ ] 点击「检查更新…」出现进度小窗「正在检查更新…」；检查中再次点击菜单不会并发重复发起请求。
- [ ] 无可用新版（当前 `versionCode` ≥ 远端）时，弹出「已是最新版本」提示并显示当前版本号。
- [ ] 无新发布（404）或断网时，弹出可读中文错误提示；遇到 403 / 429 限流时提示「请换个网络或稍后再试」而非仅显示数字状态码。
- [ ] 发现新版（远端 `versionCode` > 当前）时，弹窗展示新版本名、当前版本名与可滚动更新说明，提供「更新并重启」与「以后再说」。
- [ ] 点击「更新并重启」弹出进度小窗并支持「取消」；取消后不会继续弹窗或残留文件。
- [ ] 在可写目录运行（不限于 `/Applications`）且签名校验通过，或仅因 ad-hoc 构建无法比对签名身份时：完成下载与校验后自动替换当前运行的 App 并重新打开，且清理临时工作目录。
- [ ] 在「Suoying Signing」签名的构建上：同一证书签名的新版自动替换并重启，**重启后辅助功能与屏幕录制仍是已授权**；换了证书、ad-hoc 签名、篡改包或 `CFBundleIdentifier` 不一致的新包被拒绝并自动删除临时目录。
- [ ] 将 App 放到只读或无写入权限的目录运行并触发更新时：不崩溃，退回访达手动安装弹窗，点击「在访达中显示并退出」可在访达中定位到解压出的 `Suoying.app` 并退出当前实例。
- [ ] 启动自动检查：开启开关后重启 App，即使刚检查过，约 30 秒后也会自动检查；断网时静默不弹窗；发现新版弹出一次并点「以后再说」后，再次重启不会对同一 `versionCode` 重复弹窗，但手动点「检查更新…」仍能看到新版。
- [ ] 关闭「自动检查更新」后重启，等待 30 秒以上不会发起自动检查请求。

## 8. 已知局限（MVP 刻意不做，或公开 API 做不到）

- **聚焦可靠性**：只用 AX `kAXRaiseAction` + `NSRunningApplication.activate`。macOS 14 起 `activate` 只是「建议」，偶发「窗口提起来了但键盘焦点没过去」。App 会读回 `kAXFocusedWindowAttribute` 验证并重试一次。根治要用私有 SLPS（方案 V1）。
- **窗口身份**：没有用私有的 `_AXUIElementGetWindow`，改为按「同 pid + 位置尺寸」把 AX 窗口和 CGWindowList 对上，以拿到 CGWindowID（截图）、layer、是否在当前 Space。两扇窗口完全重叠且标题相同时可能配错缩略图；窗口在枚举瞬间移动也可能暂时配不上（此时显示图标，不判定 Space）。
- **只限当前 Space（全屏窗口例外）**：其他普通 Space 的窗口需要私有 API，放后期。其他 Space 上的全屏窗口按「普通层、不在屏幕上、尺寸正好铺满某块屏幕」从 CGWindowList 认出来一并列出；它曾在当前 Space 出现过时沿用当时的 AX 元素聚焦，否则只能激活应用（由系统决定切到哪扇窗口）。同一应用从没被 AX 见过的多扇全屏窗口，在没有屏幕录制权限（拿不到标题）时只列一扇。「全屏时也显示菜单栏」打开时按 `AppleMenuBarVisibleInFullscreen` 偏好额外认「让出菜单栏」的全屏帧。
- 原生标签页窗口只出现当前标签（与方案坑 7 一致）。
- Stage Manager 未测试，建议先关闭。
- 设置窗口、自定义快捷键、粘性模式、纵向搜索 / 拼音、窗口动作、多屏出现位置选项、排除规则：V1。
- **Dock 悬停预览：整体延后**（方案路线图第 6–7 周，不在 MVP 内）。
