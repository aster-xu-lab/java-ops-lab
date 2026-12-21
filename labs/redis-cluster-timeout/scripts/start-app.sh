#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

compile_lab
stop_app
wait_redis "${STANDALONE_PORT}"

nohup java -cp "${CLASSES_DIR}" lab.redis.BizApp \
  "${APP_PORT}" 127.0.0.1 "${STANDALONE_PORT}" "${WORKERS}" "${CONNECT_TIMEOUT_MS}" "${SO_TIMEOUT_MS}" \
  >"${RUN_DIR}/app.log" 2>&1 &
echo $! >"${RUN_DIR}/app.pid"
wait_http "${APP_URL}/health"
echo "BizApp pid=$(cat "${RUN_DIR}/app.pid") url=${APP_URL} soTimeoutMs=${SO_TIMEOUT_MS} workers=${WORKERS}"
