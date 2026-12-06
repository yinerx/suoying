#!/bin/bash
# 开发循环：只改了 ui/（TSX）时，不用重新构建 App，也不用重新授权。
#
#   git pull && tools/install-ui-dev.sh
#
# 把 ui/ 打包到开发目录 ~/Library/Application Support/io.github.yinerx.suoying/ui-dev/。
# 正在运行的 Debug 构建监视这个目录，文件一变就重新加载界面（Release 构建不读开发目录）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEV_DIR="$HOME/Library/Application Support/io.github.yinerx.suoying/ui-dev"

"$ROOT/tools/build-ui.sh" "$DEV_DIR"
echo "已写入开发目录；运行中的 Debug 版梭影会自动重新加载界面。"
