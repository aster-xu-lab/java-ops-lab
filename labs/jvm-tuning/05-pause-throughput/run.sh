#!/usr/bin/env bash
set -euo pipefail
LAB_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../scripts/common.sh
source "$LAB_DIR/../scripts/common.sh"
need_jdk
compile_with_common "$LAB_DIR"
mkdir -p "$LAB_DIR/out"

HEAP="-Xms64m -Xmx64m"
ARGS=(80000 16384 256)
RESULT="$LAB_DIR/out/compare.txt"
: >"$RESULT"

run_one() {
  local name="$1"
  shift
  local log="$LAB_DIR/out/${name}-gc.log"
  rm -f "$log"
  echo "-- collector=$name --"
  local GC_LOG_ARGS=()
  gc_log_args "$log" GC_LOG_ARGS
  # 额外 GC 参数由调用方传入
  local stdout
  stdout=$(java $HEAP "$@" \
    "${GC_LOG_ARGS[@]}" \
    -cp "$LAB_DIR/out/classes" jvmlab.PauseWorkload "${ARGS[@]}")
  echo "$stdout"
  local wall
  wall=$(echo "$stdout" | sed -n 's/.*wall_ms=\([0-9]*\).*/\1/p')
  read -r count sum max <<<"$(summarize_pauses "$log")"
  echo "collector=$name wall_ms=$wall pause_count=$count pause_sum_ms=$sum pause_max_ms=$max" | tee -a "$RESULT"
}

echo "== 05 停顿与吞吐对比（同一负载、同一堆） =="
echo "java_major=$(java_major) gc_log_style=$(gc_log_style)"
echo "堆: $HEAP  负载: PauseWorkload ${ARGS[*]}"
echo "说明: 数字只代表本次机器与本次负载，不能外推成生产结论。"

run_one serial -XX:+UseSerialGC
run_one parallel -XX:+UseParallelGC
run_one g1 -XX:+UseG1GC

echo "--- 对比表 ---"
cat "$RESULT"

# 三个收集器都必须跑完并解析到 Pause
for name in serial parallel g1; do
  if ! grep -q "collector=$name " "$RESULT"; then
    echo "FAIL: 缺少 $name 结果"
    exit 1
  fi
  count=$(grep "collector=$name " "$RESULT" | sed -n 's/.*pause_count=\([0-9]*\).*/\1/p')
  if [[ "${count:-0}" -lt 1 ]]; then
    echo "FAIL: $name 未解析到 Pause"
    exit 1
  fi
done
echo "PASS: Serial / Parallel / G1 均完成，结果见 $RESULT"
