#!/bin/bash
# 生成 nsh 界面包的签名密钥（只做一次；Mac 或 Linux 都行，需要 nsh CLI 0.8.1）。
#
#   tools/make-ui-keys.sh
#
# 产物（都在 ~/.suoying-signing/ui/，权限 700，不进仓库）：
#   root.secret / root.pub        根密钥：只用来给发布密钥签证书。root.secret 请离线备份，丢了就得换根公钥、发新 App。
#   release.secret / release.pub  发布密钥：CI 用它签界面包（存进 GitHub secrets）。
#   release.cert                  根密钥给发布密钥签的证书，只允许签 io.github.yinerx.suoying.ui，有效 3 年。
#
# 另外把根公钥复制到 App/Resources/ui-root.pub：App 只信任它签过的界面包。
# 公钥不是秘密，可以提交；不想提交的话，在 GitHub 仓库变量 SUOYING_UI_ROOT_PUB 里填同样的内容，CI 会补上。
#
# 证书到期前用 `--renew` 重新签一张发布证书（根密钥、根公钥不变，已发的 App 不受影响）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIR="$HOME/.suoying-signing/ui"
APP_ID="io.github.yinerx.suoying.ui"
DAYS=1095
export PATH="$HOME/.local/bin:$HOME/.nsh/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

command -v nsh >/dev/null 2>&1 || { echo "error: 找不到 nsh CLI（BUILD.md 第 1 节）" >&2; exit 1; }

certify() {
  nsh certify --root "$DIR/root.secret" --key "$DIR/release.pub" --apps "$APP_ID" --days "$DAYS" --out "$DIR/release.cert"
  echo "发布证书已写到 $DIR/release.cert（有效 $DAYS 天）"
}

if [ "${1:-}" = "--renew" ]; then
  [ -f "$DIR/root.secret" ] || { echo "error: 没有 $DIR/root.secret" >&2; exit 1; }
  certify
  echo "记得更新 GitHub secret SUOYING_UI_RELEASE_CERT：base64 < \"$DIR/release.cert\" | tr -d '\\n'"
  exit 0
fi

if [ -e "$DIR/root.secret" ]; then
  echo "error: $DIR/root.secret 已存在。重新生成会换掉根公钥，已发的 App 将不再接受新界面包；" >&2
  echo "       只是证书快到期的话用 --renew。确实要重来，先手动挪走 $DIR。" >&2
  exit 1
fi

mkdir -p "$DIR"
chmod 700 "$DIR"
nsh keygen "$DIR/root"
nsh keygen "$DIR/release"
chmod 600 "$DIR"/*.secret
certify
cp "$DIR/root.pub" "$ROOT/App/Resources/ui-root.pub"

cat <<EOF

完成。接下来：

1. 离线备份 $DIR/root.secret（例如加密 U 盘或密码管理器）。不要上传到任何地方。

2. 在 GitHub 仓库 Settings → Secrets and variables → Actions 添加：
   Secrets
     SUOYING_UI_RELEASE_SECRET  = \$(base64 < "$DIR/release.secret" | tr -d '\\n')
     SUOYING_UI_RELEASE_CERT    = \$(base64 < "$DIR/release.cert" | tr -d '\\n')
   Variables（只在不提交 ui-root.pub 时需要）
     SUOYING_UI_ROOT_PUB        = $(cat "$DIR/root.pub")

3. 根公钥已复制到 App/Resources/ui-root.pub。重新 xcodegen generate 后构建的 App 才会加载签名界面包。
EOF
