#!/usr/bin/env bash
# 用法: load.sh <url> [concurrency] [duration_sec] [max_time]
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

URL="${1:?url required}"
CONCURRENCY="${2:-20}"
DURATION_SEC="${3:-12}"
MAX_TIME="${4:-15}"

echo "[info] load url=${URL} concurrency=${CONCURRENCY} duration=${DURATION_SEC}s max_time=${MAX_TIME}"

end_at=$((SECONDS + DURATION_SEC))
stat_dir="${RUN_DIR}/load-stats.$$"
mkdir -p "${stat_dir}"
pids=()

worker() {
  local id="$1"
  local ok=0 fail=0
  local sum=0
  while (( SECONDS < end_at )); do
    local out code time
    out="$(curl -s -o /dev/null -w '%{http_code} %{time_total}' --max-time "${MAX_TIME}" \
      "${URL}" || echo "000 0")"
    code="${out%% *}"
    time="${out##* }"
    if [[ "${code}" == "200" ]]; then
      ok=$((ok + 1))
    else
      fail=$((fail + 1))
    fi
    # 累计毫秒，粗算平均
    ms="$(python3 -c "print(int(float('${time}')*1000))" 2>/dev/null || echo 0)"
    sum=$((sum + ms))
  done
  echo "${ok}" >"${stat_dir}/ok.${id}"
  echo "${fail}" >"${stat_dir}/fail.${id}"
  echo "${sum}" >"${stat_dir}/sum.${id}"
}

for ((i = 1; i <= CONCURRENCY; i++)); do
  worker "${i}" &
  pids+=($!)
done

for pid in "${pids[@]}"; do
  wait "${pid}" || true
done

ok=0
fail=0
sum=0
for f in "${stat_dir}"/ok.*; do
  [[ -f "${f}" ]] || continue
  ok=$((ok + $(cat "${f}")))
done
for f in "${stat_dir}"/fail.*; do
  [[ -f "${f}" ]] || continue
  fail=$((fail + $(cat "${f}")))
done
for f in "${stat_dir}"/sum.*; do
  [[ -f "${f}" ]] || continue
  sum=$((sum + $(cat "${f}")))
done
rm -rf "${stat_dir}"

total=$((ok + fail))
avg=0
if (( total > 0 )); then
  avg=$((sum / total))
fi
echo "[done] total=${total} ok=${ok} fail_or_non200=${fail} avgMs=${avg}"
