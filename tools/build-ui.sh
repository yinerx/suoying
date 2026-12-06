#!/bin/bash
# 把 TSX 界面（ui/）打包成 nsh 源码包。
#
#   tools/build-ui.sh <输出目录>      # 写出 bundle.js、app.json、capabilities.json、build.json（及 assets/）
#
# Xcode 构建时把它写进 Suoying.app/Contents/Resources/ui/（随 App 一起签名，作为兜底界面）；
# 开发时 tools/install-ui-dev.sh 用它写到开发目录，不重新构建 App。
# 只用源码包（bundle.js），不用字节码：字节码要求 nsh CLI 与 App 内的 nsh 运行时版本完全一致。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:?用法：tools/build-ui.sh <输出目录>}"
REQUIRED_NSH="0.8.1"   # 与 bridge/Cargo.toml 锁定的 nsh crate 版本一致

export PATH="$HOME/.local/bin:$HOME/.nsh/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
if ! command -v nsh >/dev/null 2>&1; then
  echo "error: 找不到 nsh CLI。安装：curl -fsSL https://nsh.dev/install.sh | NSH_VERSION=v$REQUIRED_NSH sh" >&2
  exit 1
fi
version=$(nsh --version | awk '{print $2}')
if [ "$version" != "$REQUIRED_NSH" ]; then
  echo "warning: nsh CLI 是 $version，App 内运行时是 $REQUIRED_NSH；建议安装同一版本（NSH_VERSION=v$REQUIRED_NSH）。" >&2
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
nsh build --release "$ROOT/ui" -o "$TMP"
mkdir -p "$OUT"
rm -f "$OUT/bundle.js" "$OUT/bundle.js.map" "$OUT/bundle.nshc" "$OUT/app.json" "$OUT/capabilities.json" "$OUT/build.json"
cp "$TMP/bundle.js" "$TMP/app.json" "$TMP/capabilities.json" "$OUT/"
if [ -d "$TMP/assets" ]; then
  rm -rf "$OUT/assets"
  cp -R "$TMP/assets" "$OUT/assets"
fi
# build.json：这份界面的版本与 build（取自 ui/nsh.json）。宿主拿它和单独安装的签名包比新旧。
ui_version=$(sed -n 's/.*"version" *: *"\([^"]*\)".*/\1/p' "$ROOT/ui/nsh.json" | head -1)
ui_build=$(sed -n 's/.*"build" *: *\([0-9][0-9]*\).*/\1/p' "$ROOT/ui/nsh.json" | head -1)
printf '{"version":"%s","build":%s}\n' "${ui_version:-0.0.0}" "${ui_build:-0}" > "$OUT/build.json"
echo "ui: $OUT (version ${ui_version:-?}, build ${ui_build:-?})"
