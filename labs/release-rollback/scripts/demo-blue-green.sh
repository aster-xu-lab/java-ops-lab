#!/usr/bin/env bash
# 蓝绿：两套进程同时在，入口一次切到新颜色；回滚是把入口切回旧颜色。
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

if [[ ! -f "${RELEASES_DIR}/1.0.0/app.jar" || ! -d "${OUT_DIR}/proxy-classes" ]]; then
  "$(cd "$(dirname "$0")" && pwd)/build.sh"
fi

start_jar "1.0.0" "${BLUE_PORT}" "blue" "${RUN_DIR}/blue.pid" "${RUN_DIR}/blue.log"
start_jar "1.1.0" "${GREEN_PORT}" "green" "${RUN_DIR}/green.pid" "${RUN_DIR}/green.log"

stop_pidfile "${RUN_DIR}/bg-proxy.pid"
java -cp "${OUT_DIR}/proxy-classes" lab.release.TrafficProxy \
  "${BG_PROXY_PORT}" "http://127.0.0.1:${BLUE_PORT}" \
  >"${RUN_DIR}/bg-proxy.log" 2>&1 &
echo $! >"${RUN_DIR}/bg-proxy.pid"
wait_http "http://127.0.0.1:${BG_PROXY_PORT}/health"

echo "入口指向蓝: $(curl -sS http://127.0.0.1:${BG_PROXY_PORT}/api/version)"
curl -sS -X POST "http://127.0.0.1:${BG_PROXY_PORT}/admin/backends?url=http://127.0.0.1:${GREEN_PORT}" >/dev/null
echo "切到绿: $(curl -sS http://127.0.0.1:${BG_PROXY_PORT}/api/version)"
curl -sS -X POST "http://127.0.0.1:${BG_PROXY_PORT}/admin/backends?url=http://127.0.0.1:${BLUE_PORT}" >/dev/null
echo "回滚到蓝: $(curl -sS http://127.0.0.1:${BG_PROXY_PORT}/api/version)"
