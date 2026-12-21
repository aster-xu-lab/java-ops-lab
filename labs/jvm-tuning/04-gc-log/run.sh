#!/usr/bin/env bash
set -euo pipefail
LAB_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../scripts/common.sh
source "$LAB_DIR/../scripts/common.sh"
need_jdk
compile_with_common "$LAB_DIR"
mkdir -p "$LAB_DIR/out"
LOG="$LAB_DIR/out/gc.log"
rm -f "$LOG"

GC_LOG_ARGS=()
gc_log_args "$LOG" GC_LOG_ARGS
STYLE="$(gc_log_style)"

echo "== 04 GC 日志 =="
echo "java_major=$(java_major) gc_log_style=$STYLE"
echo "命令: java -Xms32m -Xmx32m -XX:+UseG1GC ${GC_LOG_ARGS[*]} ..."
java -Xms32m -Xmx32m -XX:+UseG1GC \
  "${GC_LOG_ARGS[@]}" \
  -cp "$LAB_DIR/out/classes" jvmlab.GcLogWorkload 40 80 65536 32 \
  | tee "$LAB_DIR/out/stdout.txt"

echo "--- 日志前 25 行 ---"
head -n 25 "$LOG"
echo "--- Pause 行摘录 ---"
excerpt_gc_pauses "$LOG" | head -n 15 || true

read -r count sum max <<<"$(summarize_pauses "$LOG")"
young=$(count_young_gc "$LOG")
full=$(count_full_gc "$LOG")
echo "parsed_pause_count=$count sum_ms=$sum max_ms=$max young_lines=$young full_lines=$full"

{
  echo "java_major=$(java_major)"
  echo "gc_log_style=$STYLE"
  echo "pause_count=$count"
  echo "pause_sum_ms=$sum"
  echo "pause_max_ms=$max"
  echo "young_lines=$young"
  echo "full_lines=$full"
} >"$LAB_DIR/out/summary.txt"

if [[ ! -s "$LOG" ]]; then
  echo "FAIL: GC 日志为空"
  exit 1
fi
if [[ "$count" -lt 1 ]]; then
  echo "FAIL: 未解析到 Pause"
  exit 1
fi
if ! grep -q "Using G1" "$LOG" \
  && ! grep -q "Using The Garbage-First" "$LOG" \
  && ! grep -q "UseG1GC" "$LOG"; then
  # 文案因版本略有差别，至少要有 gc 相关信息
  if ! grep -qi "gc" "$LOG"; then
    echo "FAIL: 日志不像 GC 日志"
    exit 1
  fi
fi
echo "PASS: 已生成并解析 GC 日志"
