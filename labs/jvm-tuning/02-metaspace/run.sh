#!/usr/bin/env bash
set -euo pipefail
LAB_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../scripts/common.sh
source "$LAB_DIR/../scripts/common.sh"
need_jdk
compile_with_common "$LAB_DIR"
mkdir -p "$LAB_DIR/out"

echo "== 02 元空间 / 类加载器泄漏 =="
echo "命令: java -Xmx64m -XX:MetaspaceSize=16m -XX:MaxMetaspaceSize=16m ..."
set +e
java -Xms32m -Xmx64m \
  -XX:MetaspaceSize=16m \
  -XX:MaxMetaspaceSize=16m \
  -cp "$LAB_DIR/out/classes" jvmlab.MetaspaceOom 200000 \
  >"$LAB_DIR/out/stdout.txt" 2>"$LAB_DIR/out/stderr.txt"
code=$?
set -e

echo "exit=$code"
echo "--- stdout tail ---"
tail -n 8 "$LAB_DIR/out/stdout.txt" || true
echo "--- stderr tail ---"
tail -n 20 "$LAB_DIR/out/stderr.txt" || true

if grep -q "Metaspace" "$LAB_DIR/out/stderr.txt" "$LAB_DIR/out/stdout.txt"; then
  echo "PASS: 捕获 Metaspace OOM"
  exit 0
fi
# 少数 JDK 文案可能是 Compressed class space；本实验也算命中元数据区耗尽
if grep -q "Compressed class space" "$LAB_DIR/out/stderr.txt" "$LAB_DIR/out/stdout.txt"; then
  echo "PASS: 捕获 Compressed class space OOM"
  exit 0
fi
echo "FAIL: 未看到 Metaspace / Compressed class space"
exit 1
