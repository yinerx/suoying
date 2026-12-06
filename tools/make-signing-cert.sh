#!/bin/bash
# 在 Mac 上生成梭影的固定签名身份：自签名代码签名证书「Suoying Signing」。
#
# 为什么：辅助功能 / 屏幕录制权限（TCC）按代码签名的 designated requirement 记账。
# ad-hoc 签名的 requirement 是 cdhash，每次构建都变，系统就当成「另一个 App」要求重新授权；
# 用同一张证书签名后 requirement 变成「identifier + 证书」，重新构建、App 内更新都不再丢权限。
#
# 做的事：
#   1. 用系统自带的 /usr/bin/openssl（LibreSSL）生成 10 年有效期的 codeSigning 证书与私钥；
#   2. 导入登录钥匙串，只允许 /usr/bin/codesign 使用私钥；
#   3. 把证书设为「代码签名：始终信任」（会弹一次系统密码框）；
#   4. 导出 suoying-signing.p12 与随机口令到 ~/.suoying-signing/（权限 700），供 CI 的 GitHub secrets 使用。
#
# 证书、私钥、p12 都不要提交进仓库。重复运行时若证书已存在则什么也不做。
set -euo pipefail

NAME="Suoying Signing"
OUT_DIR="${SUOYING_SIGNING_DIR:-$HOME/.suoying-signing}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
OPENSSL=/usr/bin/openssl

if [ "$(uname -s)" != "Darwin" ]; then
  echo "只能在 macOS 上运行。" >&2
  exit 1
fi

if security find-identity -v -p codesigning | grep -q "\"$NAME\""; then
  echo "钥匙串里已有有效的「$NAME」签名身份，无需重复生成："
  security find-identity -v -p codesigning | grep "\"$NAME\""
  exit 0
fi

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
  echo "钥匙串里已有名为「$NAME」的证书，但它不是有效的代码签名身份（可能缺私钥或未被信任）。" >&2
  echo "请在「钥匙串访问」里删掉这张证书（及对应私钥）后重新运行本脚本。" >&2
  exit 1
fi

umask 077
mkdir -p "$OUT_DIR"
chmod 700 "$OUT_DIR"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/openssl.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no

[dn]
CN = $NAME

[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF

"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -sha256 -days 3650 \
  -config "$WORK/openssl.cnf" -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null

PASSWORD=$("$OPENSSL" rand -hex 24)
"$OPENSSL" pkcs12 -export -name "$NAME" \
  -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
  -out "$OUT_DIR/suoying-signing.p12" -passout "pass:$PASSWORD"
printf '%s\n' "$PASSWORD" > "$OUT_DIR/p12-password.txt"
cp "$WORK/cert.pem" "$OUT_DIR/suoying-signing.cer.pem"

security import "$OUT_DIR/suoying-signing.p12" -k "$KEYCHAIN" -P "$PASSWORD" -T /usr/bin/codesign
echo "接下来系统会要求输入登录密码，把证书设为「代码签名：始终信任」。"
security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$WORK/cert.pem"

echo
security find-identity -v -p codesigning | grep "\"$NAME\"" || {
  echo "导入后仍找不到有效的「$NAME」签名身份，请在「钥匙串访问」里检查证书信任设置。" >&2
  exit 1
}

cat <<EOF

完成。本机构建会用「$NAME」签名（project.yml 已配置），重新构建后权限不会再丢。
从 ad-hoc 构建切换过来后，请最后一次在 系统设置 → 隐私与安全性 里删掉旧的「Suoying」条目并重新授权。

CI 发版用同一张证书签名：在 GitHub 仓库 Settings → Secrets and variables → Actions 添加
  SUOYING_SIGNING_P12           ← base64 -i "$OUT_DIR/suoying-signing.p12" | pbcopy 后粘贴
  SUOYING_SIGNING_P12_PASSWORD  ← cat "$OUT_DIR/p12-password.txt" | pbcopy 后粘贴

请妥善备份 $OUT_DIR（丢了证书就得换新证书，用户需要重新授权一次）。
EOF
