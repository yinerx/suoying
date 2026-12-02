# 交接：梭影 Suoying —— App 内检查更新

> 全新会话的唯一上下文。先读本文，再读代码（`App/Sources/App/`、`Sources/SwitcherCore/`、`project.yml`、`.github/workflows/build.yml`、`BUILD.md`）。可选读 `docs/HANDOFF-liquid-glass.md` 了解项目背景（那是上一个任务的交接，其中「本次任务」一节与你无关）。

## 1. 项目
原生 Swift macOS 菜单栏 App「梭影 / Suoying」（Bundle ID `io.github.yinerx.suoying`，LSUIElement，无 Dock 图标、无主窗口、无设置窗口）。窗口切换器：⌥Tab 呼出面板，ScreenCaptureKit 缩略图，AX 聚焦。仓库 `github.com/yinerx/suoying`（私有，计划转公开）。非沙盒 + Hardened Runtime，Developer ID 签名 + 公证分发（尚未配置证书），不上 App Store。

## 2. 结构
- `Sources/SwitcherCore/`：纯逻辑，只依赖 Foundation/标准库，SwiftPM 库 + Xcode framework 双用，`swift test` 可单独跑。
- `Tests/SwitcherCoreTests/`：XCTest（约 72 个）。新逻辑的测试放这里。
- `App/Sources/App/`：`AppDelegate`（入口，`applicationDidFinishLaunching` 里装配）、`StatusMenuController`（菜单栏菜单，全部设置都在这个菜单里，用 NSMenuItem 开关）、`Preferences`（UserDefaults 键与默认值，`registerDefaults()`）、`L10n`（文案：`tr(key, 中文默认值)`，同时有 `App/Resources/zh-Hans.lproj` 与 `en.lproj` 的 `Localizable.strings`）、`Theme`。
- `App/Sources/Permissions/`、`App/Sources/Core/`、`App/Sources/Switcher/`：权限引导、窗口枚举/缩略图/聚焦、面板。与本任务无关，不要动。
- `project.yml`（XcodeGen 生成 `Suoying.xcodeproj`，不提交 xcodeproj）、`Package.swift`、`App/Info.plist`、`App/Suoying.entitlements`、`BUILD.md`、`README.md`。
- 新增 Swift 文件：`Sources/SwitcherCore` 下的会自动被 SwiftPM 与 XcodeGen 收录；`App/Sources` 下同理（XcodeGen 按目录收录）。

## 3. 版本号
`project.yml` 里已将版本更新为 `MARKETING_VERSION: "0.0.2"`（→ `CFBundleShortVersionString` = `versionName`）、`CURRENT_PROJECT_VERSION: "2"`（→ `CFBundleVersion` = `versionCode`，整数），此变更位于分支 `feat/update-check` 上（已有的 tag `0.0.1` 保持不变，下一次发版的 tag 将为 `0.0.2`）。`App/Info.plist` 已引用这两个变量。

## 4. 现有 CI
`.github/workflows/build.yml`：触发 `push` main、tags（`[0-9]*`、`v*`）、PR、手动；runner `macos-26`；步骤 xcodegen → `swift test` → `xcodebuild test` → Release 构建（ad-hoc 签名 `CODE_SIGN_IDENTITY=-`）→ `ditto -c -k --sequesterRsrc --keepParent` 打成 `dist/Suoying.zip` → `upload-artifact`。`permissions: contents: read`。目前**不会**创建 Release。

## 5. 构建与测试（由调度方在 Mac 上执行，你在 Linux 上写代码、不能编译）
Linux 机器没有 Swift 工具链，你不能编译或运行测试。写代码时要格外仔细，自己多审几遍语法与类型。Mac 上流程：`xcodegen generate` → `swift test` → `xcodebuild test -project Suoying.xcodeproj -scheme Suoying -destination 'platform=macOS'` → Debug 构建，ad-hoc 签名。有错误日志调度方会贴回给你。**不要声称编译通过或真机测试过。**

## 6. 硬性约束
- 只用公开 API，禁止私有 API。最低 macOS 26.0。
- 任何函数圈复杂度 ≤ 10，超过就拆。
- 纯逻辑放 `Sources/SwitcherCore` 并写单元测试；网络层可注入（协议/闭包），测试里用假实现，不发真实网络请求。
- UI 文案中文（同时补 `en.lproj`，键走 `L10n`）。
- git 作者：`yinerx <195466627+yinerx@users.noreply.github.com>`；不打 tag、不发 Release、不转公开、不 push main、不提交密钥。
- 不要碰切换面板、热键、权限相关代码。

## 7. 银耳的「检查更新」规范（yiner-dev，逐条遵守）
1. 每次发版，自动发布流程在 Release 上挂两个附件：安装包（ZIP 或 DMG）和 `latest.json`；`latest.json` 至少含 `versionCode`、`versionName`、`changelog`、`downloadUrl`。
2. App 检查更新先读 `https://github.com/yinerx/suoying/releases/latest/download/latest.json`（普通文件下载，要跟随跳转读最终内容）。
3. 判断新版只比 `versionCode` 整数，不比 `versionName`。
4. 下载用 `latest.json` 的 `downloadUrl`，不自己拼地址。
5. `api.github.com/repos/yinerx/suoying/releases/latest` 只当备用；被拒（403/429）时给用户看得懂的提示（换个网络或稍后再试），不要只显示状态码。
6. 所有请求带非空 User-Agent（如 `Suoying/<versionName> (macOS)`）。
7. 新版签名要和旧版一致，才能直接覆盖安装。

## 8. 本次任务
### 8.1 SwitcherCore（纯逻辑 + 单测）
- `latest.json` 解析（Codable；容忍多余字段；`versionCode` 接受整数，也容忍数字字符串；缺字段/类型错/空 downloadUrl 要给明确错误；downloadUrl 必须是 https）。
- 版本比较：`versionCode` 整数比较，更大才是新版。
- 错误分类：网络不通/超时、HTTP 403/429（限流或被拒，提示「换个网络或稍后再试」）、404（尚无发布）、其他状态码、JSON 格式不对；每类映射成一个枚举，并提供面向用户的中文说明（说明文本可放 App 层 L10n，核心里只放分类）。
- 自动检查的频率判定（距上次检查是否已超过间隔，纯函数，时间可注入）。
- 备用接口 `api.github.com/.../releases/latest` 响应的解析：从 `assets` 里找 `latest.json` 的 `browser_download_url`，再读它；或在没有该附件时报「无法判断」，**不要**靠 `tag_name`/`name` 比版本。你来选择最简单可靠的做法并说明。

### 8.2 App 层
- 可注入的网络层：协议 `UpdateFetching`（或类似）+ 基于 `URLSession` 的实现（跟随跳转、超时 15 秒左右、带 User-Agent、`Accept` 合适）。
- 更新检查服务：主源 → 失败且属于可重试类（网络错误/403/429/5xx）时才试备用 → 汇总结果。
- 菜单栏菜单加「检查更新…」入口（手动检查：显示检查中/已是最新/发现新版/出错，用 NSAlert 或简洁窗口，中文）；菜单里再加一个可关闭的「自动检查更新」开关（默认开）。
- 启动后适度自动检查：启动后延迟约 30 秒，且距上次检查 ≥ 24 小时才查；失败静默（不弹窗打扰），只有发现新版时才提示一次（同一版本被用户「忽略/稍后」后不再重复弹，记录在 UserDefaults）。
- 发现新版后：展示 versionName、changelog，提供「下载」。下载用 `downloadUrl`。下载并解压 ZIP 后，**校验新包的代码签名与当前运行的 App 一致**（用 Security.framework 公开 API，如 `SecStaticCode`/`SecRequirement`，比较签名身份；ad-hoc 签名的开发构建无稳定身份，这种情况要降级成「无法校验，仅手动安装」并说明，不要静默放行也不要崩）。通过校验后在 Finder 中显示新版并提示用户拖入「应用程序」替换，或实现「替换并重启」——你评估后选一种，**优先选最小且稳妥的**，说明理由；不要引入第三方依赖（不用 Sparkle）。
- `Preferences` 加所需键并 `registerDefaults`。
- 是否需要网络权限相关改动：App 非沙盒，不需要 entitlements 改动；如你认为需要请说明。

### 8.3 发布流程（latest.json 自动挂 Release）
修改 `.github/workflows/build.yml`（只改工作流文件，**不要真的触发**）：在推 tag 时，在现有构建打包之后，增加一个 release 步骤/作业：
- `permissions` 里只给需要创建 Release 的 job 加 `contents: write`，其他 job 仍为 read。
- 从构建出的 App 的 Info.plist 读 `CFBundleShortVersionString` → `versionName`、`CFBundleVersion` → `versionCode`（整数），生成 `dist/latest.json`：`versionCode`、`versionName`、`changelog`（用 `git log` 自上一个 tag 以来的提交标题，或 GitHub 自动生成的 release notes，二选一并说明）、`downloadUrl`（`https://github.com/yinerx/suoying/releases/download/<tag>/Suoying.zip`，tag 取 `GITHUB_REF_NAME`）、可选 `sha256`、`minimumSystemVersion`、`publishedAt`。用 `jq` 或 `plutil` + `jq` 生成，保证 JSON 转义正确（changelog 含引号/换行）。
- 校验：tag 对应的版本与 Info.plist 不一致时只给警告或失败，你选并说明（注意：不要因此让现有分支/PR 构建失败；release 步骤只在 `refs/tags/` 上运行）。
- 用 `gh release create "$GITHUB_REF_NAME" dist/Suoying.zip dist/latest.json --title ... --notes-file ...`（或 softprops/action-gh-release，二选一，pin 到固定版本）。`latest.json` 与 `Suoying.zip` 的文件名固定。
- 不要把工作流改成会在 main 或 PR 上发版。
- 现有构建只做 ad-hoc 签名；工作流里写明白：**要让新旧版本能直接覆盖安装，发版必须用同一个 Developer ID 证书签名（尚未配置），当前 ad-hoc 签名每次构建身份都不同。**不要写入任何证书/密码，不要假设有 secrets；如要接入签名，在 `BUILD.md` 或 workflow 注释里留出接入点说明即可。
- 同步更新 `BUILD.md`/`README.md`：发版步骤、latest.json 格式与示例、检查更新的行为、手动测试清单。

### 8.4 测试
SwitcherCore 单测：解析（正常/多余字段/缺字段/类型错/空 URL/非 https）、版本比较（相等、更大、更小、versionName 不参与比较，例如 versionName 更大但 versionCode 更小则不是新版）、错误分类（各状态码、网络错误）、备用接口解析、频率判定。App 层的服务如果依赖纯逻辑以外的东西，尽量把决策下沉到 SwitcherCore 再测。

## 9. 完成时回复
英文或中文都行（调度方会翻译）。请列出：改/新增了哪些文件、各自作用；`latest.json` 示例；选择的签名校验/安装方式及理由；备用接口的做法；工作流现在做了什么（以及哪些没法验证）；未验证项与风险；逐条自查（上面 7 条规范 + 约束：哪条没满足、为什么；确认没有凭记忆写的不确定 API——不确定的 API 请标「未核实」，Mac 编译时会暴露）。完成后在仓库里本地 commit（作者见上），不 push。
