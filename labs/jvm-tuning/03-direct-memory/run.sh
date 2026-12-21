#!/usr/bin/env bash
set -euo pipefail
LAB_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../scripts/common.sh
source "$LAB_DIR/../scripts/common.sh"
need_jdk
compile_with_common "$LAB_DIR"
mkdir -p "$LAB_DIR/out"

echo "== 03 直接内存 =="
echo "命令: java -Xmx64m -XX:MaxDirectMemorySize=16m ..."
set +e
java -Xms32m -Xmx64m \
  -XX:MaxDirectMemorySize=16m \
  -cp "$LAB_DIR/out/classes" jvmlab.DirectMemoryOom 4 \
  >"$LAB_DIR/out/stdout.txt" 2>"$LAB_DIR/out/stderr.txt"
code=$?
set -e

echo "exit=$code"
tail -n 15 "$LAB_DIR/out/stderr.txt" || true
if ! grep -qi "direct buffer memory" "$LAB_DIR/out/stderr.txt" "$LAB_DIR/out/stdout.txt"; then
  echo "FAIL: 未看到 Direct buffer memory"
  exit 1
fi
echo "PASS: 捕获 Direct buffer memory"
