#!/usr/bin/env bash
set -euo pipefail
LAB_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../scripts/common.sh
source "$LAB_DIR/../scripts/common.sh"
need_jdk
compile_with_common "$LAB_DIR"
mkdir -p "$LAB_DIR/out"
rm -f "$LAB_DIR/out/heap.hprof"

echo "== 01 堆溢出 =="
echo "命令: java -Xms32m -Xmx32m -XX:+HeapDumpOnOutOfMemoryError -XX:HeapDumpPath=$LAB_DIR/out/heap.hprof -cp ... jvmlab.HeapOom"
set +e
java -Xms32m -Xmx32m \
  -XX:+HeapDumpOnOutOfMemoryError \
  -XX:HeapDumpPath="$LAB_DIR/out/heap.hprof" \
  -cp "$LAB_DIR/out/classes" jvmlab.HeapOom 1 \
  >"$LAB_DIR/out/stdout.txt" 2>"$LAB_DIR/out/stderr.txt"
code=$?
set -e

echo "exit=$code"
echo "--- stdout tail ---"
tail -n 12 "$LAB_DIR/out/stdout.txt" || true
echo "--- stderr tail ---"
tail -n 20 "$LAB_DIR/out/stderr.txt" || true

if ! grep -q "Java heap space" "$LAB_DIR/out/stdout.txt" "$LAB_DIR/out/stderr.txt"; then
  echo "FAIL: 未看到 Java heap space"
  exit 1
fi
if [[ ! -f "$LAB_DIR/out/heap.hprof" ]]; then
  echo "FAIL: 未生成 heap dump"
  exit 1
fi
echo "PASS: 捕获 Java heap space，并写出 $LAB_DIR/out/heap.hprof"
# dump 仅本地排查用，体积约等于堆，跑完删除以免占磁盘
rm -f "$LAB_DIR/out/heap.hprof"
