# 命令行工具 `suoying` 输出说明

`suoying` 随梭影放在 `梭影.app/Contents/Helpers/suoying`，在「更新与关于」页可一键链接到 `~/.local/bin/suoying`。它只读打开 `~/Library/Application Support/Suoying/stats.sqlite`，梭影没在运行也能用，不联网。

## 统计口径

- **切换次数**（`total`、`top_apps`、`by_*`、`top_pairs`、`directed_pairs`、`apps`）：前台 App 从 A 变成 B 记一次 A → B，不论方式（梭影、系统 ⌘Tab、Dock、点击窗口、Spotlight、Raycast 之类的快捷键等）。**首次打开一个 App 并到前台也算一次**（A → 新 App）。锁屏界面、屏保不算；暂停记录期间、排除名单里的 App（作为目标或来源）不算。经梭影完成的切换带上梭影的触发与确认方式，其余的 `trigger` / `confirm` 都是 `other`。
- **同一个 App 内的窗口切换**记为 A → A，计入 `total`、`same_app`、`by_hour`、`directed_pairs`（单独一组、只有一个方向）、`top_pairs`（`apps` 与 `names` 是同一个 App 写两遍），以及 `--app A` 时的 `from_apps` 与 `to_apps`：
  - 经梭影的（⌘`、⌘Tab 选同 App 的另一扇窗口）按梭影的提交记一次；
  - 不经梭影的（系统 ⌘`、点击同一 App 的另一扇窗口、窗口菜单等）用辅助功能 API 读前台 App 的焦点窗口变化（`kAXFocusedWindowChangedNotification`），只认标准窗口（AXWindow / AXStandardWindow）之间的切换；对话框、sheet、浮动面板、新建窗口、因关闭或最小化被动挪过来的焦点、App 切换前后 0.6 秒内的重新聚焦都不算；梭影切完窗后的焦点变化不会再记一次。
  - `--app A` 时 A 自己会同时出现在 `from_apps` 和 `to_apps` 里，次数相同：每次在 A 内换窗口，既是从 A 切来，也是切到 A，是同一批次数，不要相加。
- **新旧数据**：旧版本只记经梭影的切换。数据库不迁移，新旧行结构相同、直接并存：`suoying status` 的 `all_switches_since` 是第一次运行新版本的日子，这一天起的数字包括所有方式，之前的日子只有经梭影的切换（`trigger` 没有 `other`）。跨这一天比较时数字会明显变大，属于口径变化。
- 同一个 App 内的窗口切换：旧版本也记过经梭影的那部分（`hourly` 的 `same_app = 1` 行，`pair_daily` 里也有 A → A），新版本照常读出，所以旧日子的 ① 与 ③ 里也会出现，只是不含不经梭影的。`window_switches_since` 是开始记录不经梭影的那部分的日子。
- **停留时长**（`dwell`）：见下文。

## 输出模式

- 标准输出是终端：对齐的中文表格（中日韩字符按两格宽对齐）。`--no-color` 或环境变量 `NO_COLOR` 关闭颜色。
- 标准输出不是终端（管道、脚本、Agent 调用）或加 `--json`：输出 JSON，键顺序固定，时间带本地时区偏移（ISO 8601），比例是 0 到 1 的小数（保留 3 位）。
- 出错时：错误写到标准错误；JSON 模式下是一行 `{"error":{"code":"…","message":"…"}}`。

## 退出码

| 退出码 | 含义 | `error.code` |
| --- | --- | --- |
| 0 | 成功 | |
| 1 | 一般错误（例如导出文件写不进去） | `write_failed` |
| 2 | 参数错误 | `invalid_argument` |
| 3 | 数据库不存在或无法读取 | `database_not_found` / `database_unreadable` |
| 4 | `--app` 指定的 App 在这个周期没有记录 | `app_not_found` |

## 周期

- `--period day|week|month`，默认 `week`；`--date YYYY-MM-DD` 指定周期里的任意一天，默认今天。
- 周从周一开始。`period.end` 是开区间（下一周期的 0 点）。
- `previous` 是上一周期。当前周期还没过完时（`same_elapsed: true`），上一周期只统计到相同的天与小时，保证可比；`change` 是相对变化，上一周期为 0 时为 `null`。
- `daily_average` = 总数 ÷ 已过天数（当前周期按已经过去的天数算，含今天）。

## `suoying stats [--json]`

```json
{
  "schema_version": 1,
  "generated_at": "2026-12-07T14:57:24+08:00",
  "period": { "type": "week", "start": "2026-11-30T00:00:00+08:00", "end": "2026-12-07T00:00:00+08:00", "timezone": "Asia/Shanghai" },
  "total": 2188,
  "daily_average": 312.6,
  "same_app": 327,
  "previous": { "total": 2206, "change": -0.008, "start": "…", "end": "…", "same_elapsed": false },
  "top_apps": [ { "bundle_id": "com.google.Chrome", "name": "Google Chrome", "count": 607, "share": 0.277 } ],
  "app_count": 10,
  "by_trigger": [ { "key": "cmd_tab", "label": "⌘Tab", "count": 459, "share": 0.756 } ],
  "by_confirm": [ { "key": "release", "label": "松开 ⌘", "count": 485, "share": 0.799 } ],
  "by_hour": [ { "hour": 0, "count": 0 } ],
  "by_day": [ { "date": "2026-11-30", "count": 116 } ],
  "busiest_day": { "date": "2026-12-03", "count": 133 },
  "peak_hour": { "weekday": 4, "hour": 10, "count": 58 },
  "top_pairs": [ { "apps": ["com.anysphere.sand", "com.google.Chrome"], "names": ["Grok Bot", "Google Chrome"], "count": 199 } ],
  "paused_ranges": [ { "start": "…", "end": null } ],
  "directed_pairs": [
    { "directions": [
      { "from": "com.apple.dt.Xcode", "from_name": "Xcode", "to": "com.apple.Terminal", "to_name": "终端", "count": 214 },
      { "from": "com.apple.Terminal", "from_name": "终端", "to": "com.apple.dt.Xcode", "to_name": "Xcode", "count": 198 }
    ] }
  ],
  "dwell": [ { "bundle_id": "com.apple.dt.Xcode", "name": "Xcode", "seconds": 62160, "visits": 41 } ]
}
```

- `same_app`：同一个 App 内切换窗口（A → A，含不经梭影的）的次数，已含在 `total` 里。
- `by_trigger.key`：`cmd_tab`、`cmd_shift_tab`、`cmd_backtick`、`other`（不经梭影）。`by_confirm.key`：`release`（松开 ⌘）、`enter`（回车）、`mouse`（点击）、`other`（不经梭影）。
- `peak_hour.weekday`：1 为周一，7 为周日。`top_pairs` 不分方向，A→B 与 B→A 合计，含 A → A（旧字段，保留兼容）。
- `directed_pairs`：主窗口统计页「① 经常来回切换的 App」的数据，分方向、不合计。每组是同一对 App 的两个方向，次数较多的方向在前；某个方向没有切换时 `count` 为 0。组按「组内较大的那个方向」降序排列（一样时按两个方向的合计），最多 10 组。排除同一个 App 自己到自己。
- `dwell`：每个 App 在前台的停留时长，按时长降序。`seconds` 是秒数（四舍五入），`visits` 是前台 App 变成它的次数。包括所有切到前台的方式（含梭影自己在前台的时间）；锁屏、显示器休眠、系统睡眠、切换到别的用户、暂停记录期间、排除的 App 都不计；键鼠无操作满 5 分钟从最后一次操作起不计，但前台 App 持有阻止显示器休眠的电源断言（`PreventUserIdleDisplaySleep` / `NoDisplaySleepAssertion`，例如正在播放视频）时照常计时。梭影的旧版本没有记录停留时长，升级之前的日子是空数组。
- `directed_pairs` 与 `dwell` 是在 `schema_version` 1 上新增的字段，追加在末尾，已有字段的含义与顺序不变。
- `--top N` 控制 `top_apps` 的条数（默认 10），`app_count` 是周期内出现过的 App 总数。加 `--compare` 时每个 App 多出 `previous_count`（上一周期同口径次数）与 `change`。`stats export --format json` 列出全部 App 并总是带对比字段。
- `--by app|trigger|confirm|hour|day|pairs|dwell` 只影响表格模式下主表格的维度；JSON 始终包含全部维度。`pairs` 是分方向的 App 对，`dwell` 是停留时长。
- 加 `--app BUNDLE_ID` 时多出 `app`（`bundle_id`、`name`），`top_apps` / `app_count` 换成 `share`（占全部切换的比例）、`from_apps`（从哪些 App 切来）、`to_apps`（切到它之后又去了哪；两者都可能含这个 App 自己，即 App 内切换窗口），`top_pairs`、`directed_pairs` 只保留含这个 App 的组合，`dwell` 只保留这个 App。

## `suoying stats export --format csv|json [--kind detail|summary|dwell] [--output 文件]`

- `json`：与 `stats --json` 相同（列出全部 App，带对比字段与 `directed_pairs`、`dwell`）。
- `csv`：UTF-8 带 BOM、CRLF 换行，Excel 和 Numbers 直接打开。`detail`（默认）每行是「日期、小时、App、Bundle ID、触发方式、确认方式、同应用、次数」；`summary` 每行是一个 App 的合计与占比；`dwell` 每行是「日期、小时、App、Bundle ID、停留秒数（一位小数）、切入次数」。
- 不加 `--output` 时写到标准输出。

## `suoying apps [--period day|week|month|all]`

`apps` 数组：`bundle_id`、`name`、`count`、`share`、`last_seen`（最后一次被切到的时间）。`all` 为全部已记录的数据。

## `suoying status`

`running`、`pid`（梭影是否在运行）；`app_version`、`app_build`、`app_path`（梭影在运行时是正在运行的那一份，否则是命令行工具所在的 App）；`database`（`path`、`exists`、`size_bytes`、`schema_version`）；`recorded_range`（`first_day`、`last_day`，切换次数与停留时长合起来算）；`all_switches_since`（从哪一天起记录所有方式的切换，`null` 表示还没运行过新版本）；`window_switches_since`（从哪一天起同一个 App 内的窗口切换也包括不经梭影的）；`total_all_time`；`paused`、`paused_since`；`excluded_apps`；`retention_months`（`null` 为永久保留）；`timezone`。

## 数据库结构版本

`database.schema_version`：1 为最初的结构；2 新增 `dwell_hourly(day, hour, bundle, duration_ms, visits)`，每个 App 每小时在前台的毫秒数与切入次数。新版梭影打开旧库时自动补表，已有数据不动。命令行工具只读打开、不改结构，读到还没升级的旧库时 `dwell` 为空数组。

## 隐私

数据库只有按小时 × App 的聚合次数与停留时长，没有窗口标题、网址或文件名。开发调试时可以用环境变量 `SUOYING_STATS_DB` 指向另一份数据库。
