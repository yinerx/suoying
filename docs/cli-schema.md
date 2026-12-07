# 命令行工具 `suoying` 输出说明

`suoying` 随梭影放在 `梭影.app/Contents/Helpers/suoying`，在「更新与关于」页可一键链接到 `~/.local/bin/suoying`。它只读打开 `~/Library/Application Support/Suoying/stats.sqlite`，梭影没在运行也能用，不联网。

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
  "paused_ranges": [ { "start": "…", "end": null } ]
}
```

- `same_app`：同一 App 内切窗口（来源与目标是同一个 App）的次数，已含在 `total` 里。
- `by_trigger.key`：`cmd_tab`、`cmd_shift_tab`、`cmd_backtick`。`by_confirm.key`：`release`（松开 ⌘）、`enter`（回车）、`mouse`（点击）。
- `peak_hour.weekday`：1 为周一，7 为周日。`top_pairs` 不分方向，A→B 与 B→A 合计。
- `--top N` 控制 `top_apps` 的条数（默认 10），`app_count` 是周期内出现过的 App 总数。加 `--compare` 时每个 App 多出 `previous_count`（上一周期同口径次数）与 `change`。`stats export --format json` 列出全部 App 并总是带对比字段。
- `--by app|trigger|confirm|hour|day` 只影响表格模式下主表格的维度；JSON 始终包含全部维度。
- 加 `--app BUNDLE_ID` 时多出 `app`（`bundle_id`、`name`），`top_apps` / `app_count` 换成 `share`（占全部切换的比例）、`from_apps`（从哪些 App 切来）、`to_apps`（切到它之后又去了哪），`top_pairs` 只保留含这个 App 的组合。

## `suoying stats export --format csv|json [--kind detail|summary] [--output 文件]`

- `json`：与 `stats --json` 相同。
- `csv`：UTF-8 带 BOM、CRLF 换行，Excel 和 Numbers 直接打开。`detail`（默认）每行是「日期、小时、App、Bundle ID、触发方式、确认方式、同应用、次数」；`summary` 每行是一个 App 的合计与占比。
- 不加 `--output` 时写到标准输出。

## `suoying apps [--period day|week|month|all]`

`apps` 数组：`bundle_id`、`name`、`count`、`share`、`last_seen`（最后一次被切到的时间）。`all` 为全部已记录的数据。

## `suoying status`

`running`、`pid`（梭影是否在运行）；`app_version`、`app_build`、`app_path`（梭影在运行时是正在运行的那一份，否则是命令行工具所在的 App）；`database`（`path`、`exists`、`size_bytes`、`schema_version`）；`recorded_range`（`first_day`、`last_day`）；`total_all_time`；`paused`、`paused_since`；`excluded_apps`；`retention_months`（`null` 为永久保留）；`timezone`。

## 隐私

数据库只有按小时 × App 的聚合次数，没有窗口标题、网址或文件名。开发调试时可以用环境变量 `SUOYING_STATS_DB` 指向另一份数据库。
