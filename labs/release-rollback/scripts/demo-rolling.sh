#!/usr/bin/env bash
# 滚动：两个实例逐个替换。过程中入口会看到新旧版本并存。回滚也要逐个换回旧包。
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

if [[ ! -f "${RELEASES_DIR}/1.0.0/app.jar" || ! -d "${OUT_DIR}/proxy-classes" ]]; then
  "$(cd "$(dirname "$0")" && pwd)/build.sh"
fi

start_jar "1.0.0" "${ROLL_A_PORT}" "roll-a" "${RUN_DIR}/roll-a.pid" "${RUN_DIR}/roll-a-1.0.0.log"
start_jar "1.0.0" "${ROLL_B_PORT}" "roll-b" "${RUN_DIR}/roll-b.pid" "${RUN_DIR}/roll-b-1.0.0.log"

stop_pidfile "${RUN_DIR}/roll-proxy.pid"
java -cp "${OUT_DIR}/proxy-classes" lab.release.TrafficProxy \
  "${ROLL_PROXY_PORT}" \
  "http://127.0.0.1:${ROLL_A_PORT}" \
  "http://127.0.0.1:${ROLL_B_PORT}" \
  >"${RUN_DIR}/roll-proxy.log" 2>&1 &
echo $! >"${RUN_DIR}/roll-proxy.pid"
wait_http "http://127.0.0.1:${ROLL_PROXY_PORT}/health"

sample() {
  local tag="$1"
  local i
  echo "-- ${tag} --"
  for ((i = 1; i <= 4; i++)); do
    curl -sS "http://127.0.0.1:${ROLL_PROXY_PORT}/api/version"
    echo
  done
}

sample "滚动前，两实例都是 1.0.0"

start_jar "1.1.0" "${ROLL_A_PORT}" "roll-a" "${RUN_DIR}/roll-a.pid" "${RUN_DIR}/roll-a-1.1.0.log"
sample "只替换 A 之后，新旧并存"

start_jar "1.1.0" "${ROLL_B_PORT}" "roll-b" "${RUN_DIR}/roll-b.pid" "${RUN_DIR}/roll-b-1.1.0.log"
sample "B 也替换后，全部 1.1.0"

start_jar "1.0.0" "${ROLL_B_PORT}" "roll-b" "${RUN_DIR}/roll-b.pid" "${RUN_DIR}/roll-b-rollback.log"
start_jar "1.0.0" "${ROLL_A_PORT}" "roll-a" "${RUN_DIR}/roll-a.pid" "${RUN_DIR}/roll-a-rollback.log"
sample "滚动回滚后，回到 1.0.0"
