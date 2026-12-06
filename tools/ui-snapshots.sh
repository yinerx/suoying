#!/bin/bash
# 在 Linux 上把 nsh 界面渲染成截图，检查 UI 改动（不需要 Mac）。
#
#   tools/ui-snapshots.sh            # 全部场景（切换面板 12 个 + 权限引导页 6 个）→ ui/.snapshots/*.png
#   SNAPSHOT=dark tools/ui-snapshots.sh   # 只跑名字里含 dark 的场景
#
# 需要：nsh CLI（与 bridge/Cargo.toml 同版本）、Swift（生成状态）、python3、xvfb-run，
# 以及 GTK 4 / WebKitGTK 6 运行库和中文字体（Debian：libgtk-4-1 libwebkitgtk-6.0-4 fonts-noto-cjk）。
# 注意：GTK 后端画不出 Liquid Glass，玻璃用半透明底近似；玻璃质感以 Mac 实机为准。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GEN="$ROOT/ui/tests/.generated"
mkdir -p "$GEN" "$ROOT/ui/.snapshots"
export PATH="$HOME/.local/bin:$HOME/.nsh/bin:$PATH"

swift_cmd() {
  if command -v swift >/dev/null 2>&1; then swift "$@"
  elif command -v mise >/dev/null 2>&1; then mise exec swift@6 -- swift "$@"
  else echo "error: 找不到 swift" >&2; return 1
  fi
}

# 1. 状态：由 SwitcherCore 现算（布局 / 外观 / 尺寸与真机同源）。
STATES_JSON="$GEN/states.json"
(cd "$ROOT" && swift_cmd run --scratch-path "${SWIFT_SCRATCH:-$ROOT/.build}" -q suoying-ui-fixtures) > "$STATES_JSON"
{ printf '// 由 tools/ui-fixtures 生成，不要手改。\nexport const fixtures = '; cat "$STATES_JSON"; printf ';\n'; } > "$GEN/states.ts"
(cd "$ROOT" && swift_cmd run --scratch-path "${SWIFT_SCRATCH:-$ROOT/.build}" -q suoying-ui-fixtures onboarding) > "$GEN/onboarding.json"
{ printf '// 由 tools/ui-fixtures 生成，不要手改。\nexport const onboardingFixtures = '; cat "$GEN/onboarding.json"; printf ';\n'; } > "$GEN/onboarding.ts"

# 2. 假缩略图与图标。
python3 "$ROOT/tools/make_ui_fixture_images.py" "$GEN/images.ts"

# 3. 截图。
cd "$ROOT/ui"
# 交互测试无头运行（要模拟宿主的处理函数，--target linux 不支持）。
for suite in tests/onboarding.logic.test.tsx tests/feather.logic.test.tsx; do
  nsh test "$suite"
done
for suite in tests/snapshots.test.tsx tests/onboarding.test.tsx; do
  xvfb-run -a -s "-screen 0 2560x1600x24" nsh test "$suite" --target linux
done
ls -1 "$ROOT/ui/.snapshots"
