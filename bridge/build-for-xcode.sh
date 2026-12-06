#!/bin/bash
# Xcode 构建前脚本：编译 nsh 宿主桥（Rust 静态库），并写出链接参数。
#
# 输出（$BRIDGE_OUT，默认 bridge/target/xcode/）：
#   libsuoying_ui_bridge.a   按 $ARCHS 编译后 lipo 合并的静态库
#   link-args.txt            rustc 报告的系统库 / framework（OTHER_LDFLAGS 用 @文件 引用）
#
# 总是用 release 配置编译 Rust：nsh 引擎在 debug 下太慢，会拖慢 ⌘Tab 的首帧。
# 需要 rustup 与目标：rustup target add aarch64-apple-darwin x86_64-apple-darwin
set -euo pipefail

cd "$(dirname "$0")"
OUT="${BRIDGE_OUT:-$PWD/target/xcode}"
mkdir -p "$OUT"

# Xcode 的脚本环境没有登录 shell 的 PATH。
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
if ! command -v cargo >/dev/null 2>&1; then
  echo "error: 找不到 cargo。请安装 Rust（https://rustup.rs），再运行 rustup target add aarch64-apple-darwin x86_64-apple-darwin" >&2
  exit 1
fi

rust_target() {
  case "$1" in
    arm64) echo aarch64-apple-darwin ;;
    x86_64) echo x86_64-apple-darwin ;;
    *) echo "error: 不支持的架构 $1" >&2; return 1 ;;
  esac
}

LIBS=()
NATIVE=""
for arch in ${ARCHS:-arm64}; do
  target=$(rust_target "$arch")
  if command -v rustup >/dev/null 2>&1 && ! rustup target list --installed | grep -qx "$target"; then
    echo "error: Rust 缺少目标 $target。运行：rustup target add $target" >&2
    exit 1
  fi
  log="$OUT/cargo-$arch.log"
  # --print native-static-libs 只在 rustc 真正重编本库时打印；没变化时沿用上一次写出的 link-args.txt。
  cargo rustc --release --lib --target "$target" -- --print native-static-libs 2>&1 | tee "$log"
  line=$(grep -o 'native-static-libs: .*' "$log" | tail -n 1 | sed 's/^native-static-libs: //' || true)
  if [ -n "$line" ]; then NATIVE="$line"; fi
  LIBS+=("target/$target/release/libsuoying_ui_bridge.a")
done

if [ ${#LIBS[@]} -eq 1 ]; then
  cp -f "${LIBS[0]}" "$OUT/libsuoying_ui_bridge.a"
else
  lipo -create "${LIBS[@]}" -output "$OUT/libsuoying_ui_bridge.a"
fi

if [ -n "$NATIVE" ]; then
  # 去掉重复项，一行一个参数（-framework X 保持成对）。
  printf '%s\n' "$NATIVE" | awk '{
    for (i = 1; i <= NF; i++) {
      arg = $i
      if (arg == "-framework") { i++; arg = arg " " $i }
      if (!(arg in seen)) { seen[arg] = 1; print arg }
    }
  }' > "$OUT/link-args.txt"
elif [ ! -s "$OUT/link-args.txt" ]; then
  if [ -n "${SUOYING_BRIDGE_RETRIED:-}" ]; then
    echo "error: 没能从 rustc 拿到 native-static-libs（见 $OUT/cargo-*.log）" >&2
    exit 1
  fi
  # 第一次构建却没拿到列表（库已是最新、rustc 没重跑）：强制重编一次本库。
  touch src/lib.rs
  SUOYING_BRIDGE_RETRIED=1 exec "$0" "$@"
fi

echo "nsh bridge: $OUT/libsuoying_ui_bridge.a"
cat "$OUT/link-args.txt"
