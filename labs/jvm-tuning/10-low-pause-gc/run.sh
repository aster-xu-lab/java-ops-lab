#!/usr/bin/env bash
set -euo pipefail
LAB_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../scripts/common.sh
source "$LAB_DIR/../scripts/common.sh"
need_jdk
compile_with_common "$LAB_DIR"
mkdir -p "$LAB_DIR/out"

# 低延迟收集器在很小堆上可能起不来，这里用 128m，仍远小于开发机内存
HEAP="-Xms128m -Xmx128m"
ARGS=(80000 16384 256)
RESULT="$LAB_DIR/out/compare.txt"
LIMIT="$LAB_DIR/out/limits.txt"
: >"$RESULT"
: >"$LIMIT"

run_one() {
  local name="$1"
  shift
  local log="$LAB_DIR/out/${name}-gc.log"
  rm -f "$log"
  echo "-- collector=$name --"
  local GC_LOG_ARGS=()
  gc_log_args "$log" GC_LOG_ARGS
  local stdout
  stdout=$(java $HEAP "$@" \
    "${GC_LOG_ARGS[@]}" \
    -cp "$LAB_DIR/out/classes" jvmlab.LowPauseWorkload "${ARGS[@]}")
  echo "$stdout"
  local wall
  wall=$(echo "$stdout" | sed -n 's/.*wall_ms=\([0-9]*\).*/\1/p')
  read -r count sum max <<<"$(summarize_pauses "$log")"
  echo "collector=$name wall_ms=$wall pause_count=$count pause_sum_ms=$sum pause_max_ms=$max" | tee -a "$RESULT"
}

echo "== 10 G1 与低延迟收集器停顿对比 =="
echo "java=$(java -version 2>&1 | head -1)"
echo "java_major=$(java_major) gc_log_style=$(gc_log_style)"
echo "堆: $HEAP  负载: LowPauseWorkload ${ARGS[*]}"
echo "说明: 数字只代表本次机器与本次负载。ZGC / Shenandoah 的 Pause 口径与 G1 不同，不能直接当排行榜。"

run_one g1 -XX:+UseG1GC
g1_count=$(grep "collector=g1 " "$RESULT" | sed -n 's/.*pause_count=\([0-9]*\).*/\1/p')
if [[ "${g1_count:-0}" -lt 1 ]]; then
  echo "FAIL: G1 未解析到 Pause"
  exit 1
fi

compared=0
if collector_starts -XX:+UseZGC; then
  run_one zgc -XX:+UseZGC
  zgc_count=$(grep "collector=zgc " "$RESULT" | sed -n 's/.*pause_count=\([0-9]*\).*/\1/p')
  if [[ "${zgc_count:-0}" -lt 1 ]]; then
    echo "FAIL: ZGC 已启动但未解析到 Pause"
    exit 1
  fi
  compared=$((compared + 1))
else
  echo "SKIP: 当前 JDK 不能启动 -XX:+UseZGC" | tee -a "$LIMIT"
  java -XX:+UseZGC -version >"$LAB_DIR/out/zgc-probe.txt" 2>&1 || true
fi

if collector_starts -XX:+UseShenandoahGC; then
  run_one shenandoah -XX:+UseShenandoahGC
  sh_count=$(grep "collector=shenandoah " "$RESULT" | sed -n 's/.*pause_count=\([0-9]*\).*/\1/p')
  if [[ "${sh_count:-0}" -lt 1 ]]; then
    echo "FAIL: Shenandoah 已启动但未解析到 Pause"
    exit 1
  fi
  compared=$((compared + 1))
else
  echo "SKIP: 当前 JDK 不能启动 -XX:+UseShenandoahGC" | tee -a "$LIMIT"
  java -XX:+UseShenandoahGC -version >"$LAB_DIR/out/shenandoah-probe.txt" 2>&1 || true
fi

echo "--- 对比表 ---"
cat "$RESULT"
if [[ -s "$LIMIT" ]]; then
  echo "--- 限制 ---"
  cat "$LIMIT"
fi

if [[ "$compared" -lt 1 ]]; then
  echo "NOTE: 当前 JDK 没有可用的 ZGC / Shenandoah，只跑了 G1。限制已写入 $LIMIT"
  echo "PASS: G1 完成；低延迟收集器在本 JDK 不可用，已记录限制"
  exit 0
fi
echo "PASS: G1 与可用的低延迟收集器均完成，结果见 $RESULT"
