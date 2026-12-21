#!/usr/bin/env bash
set -euo pipefail
LAB_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../scripts/common.sh
source "$LAB_DIR/../scripts/common.sh"
need_jdk
compile_with_common "$LAB_DIR"
mkdir -p "$LAB_DIR/out"

# 基线参数集中写在一处，回滚就是回到这一组，而不是「凭感觉改回去」
BASELINE_FLAGS="-Xms32m -Xmx32m -XX:+UseG1GC"
CANDIDATE_FLAGS="-Xms96m -Xmx96m -XX:+UseG1GC"
WORK=(50000 16384 128)

run_case() {
  local name="$1"
  local flags="$2"
  local log="$LAB_DIR/out/${name}-gc.log"
  rm -f "$log"
  echo "-- $name flags: $flags --"
  local GC_LOG_ARGS=()
  gc_log_args "$log" GC_LOG_ARGS
  local stdout
  # shellcheck disable=SC2086
  stdout=$(java $flags "${GC_LOG_ARGS[@]}" \
    -cp "$LAB_DIR/out/classes" jvmlab.TuneWorkload "${WORK[@]}")
  echo "$stdout"
  local wall
  wall=$(echo "$stdout" | sed -n 's/.*wall_ms=\([0-9]*\).*/\1/p')
  read -r count sum max <<<"$(summarize_pauses "$log")"
  echo "case=$name wall_ms=$wall pause_count=$count pause_sum_ms=$sum pause_max_ms=$max flags=$flags" \
    | tee -a "$LAB_DIR/out/cases.txt"
}

echo "== 08 调参依据与回滚 =="
echo "java_major=$(java_major) gc_log_style=$(gc_log_style)"
echo "原则: 一次只改一类参数；保留基线参数字符串；对比同一负载；不达标就回滚到基线。"
: >"$LAB_DIR/out/cases.txt"
run_case baseline "$BASELINE_FLAGS"
run_case candidate "$CANDIDATE_FLAGS"
run_case rollback "$BASELINE_FLAGS"

base_pauses=$(grep '^case=baseline ' "$LAB_DIR/out/cases.txt" | sed -n 's/.*pause_count=\([0-9]*\).*/\1/p')
cand_pauses=$(grep '^case=candidate ' "$LAB_DIR/out/cases.txt" | sed -n 's/.*pause_count=\([0-9]*\).*/\1/p')
roll_pauses=$(grep '^case=rollback ' "$LAB_DIR/out/cases.txt" | sed -n 's/.*pause_count=\([0-9]*\).*/\1/p')

echo "pause_count baseline=$base_pauses candidate=$cand_pauses rollback=$roll_pauses"

if [[ "${cand_pauses:-0}" -ge "${base_pauses:-0}" ]]; then
  echo "NOTE: 本次候选堆更大，但 Pause 次数没有下降。仍以实测为准，不把「加大堆一定更好」写成结论。"
fi
# 回滚后应重新跑基线参数；次数允许有少量波动，但必须成功解析
if [[ "${roll_pauses:-0}" -lt 1 || "${base_pauses:-0}" -lt 1 ]]; then
  echo "FAIL: 基线或回滚未解析到 Pause"
  exit 1
fi
echo "PASS: 完成 基线 → 候选 → 回滚 三轮，参数见 $LAB_DIR/out/cases.txt"
