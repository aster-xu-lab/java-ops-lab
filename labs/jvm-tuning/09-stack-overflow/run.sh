#!/usr/bin/env bash
set -euo pipefail
LAB_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../scripts/common.sh
source "$LAB_DIR/../scripts/common.sh"
need_jdk
compile_with_common "$LAB_DIR"
mkdir -p "$LAB_DIR/out"

echo "== 09 栈溢出（对照 OOM） =="
echo "命令: java -Xss256k ..."
set +e
java -Xss256k -cp "$LAB_DIR/out/classes" jvmlab.StackOverflowDemo \
  >"$LAB_DIR/out/stdout.txt" 2>"$LAB_DIR/out/stderr.txt"
code=$?
set -e
echo "exit=$code"
head -n 8 "$LAB_DIR/out/stderr.txt"
if ! grep -q "StackOverflowError" "$LAB_DIR/out/stderr.txt" "$LAB_DIR/out/stdout.txt"; then
  echo "FAIL: 未看到 StackOverflowError"
  exit 1
fi
echo "PASS: 捕获 StackOverflowError"
