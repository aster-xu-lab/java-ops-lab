#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"
compile_lab
stop_app
java -cp "${CLASSES_DIR}" lab.leak.LeakApp "${APP_PORT}" \
  >"${RUN_DIR}/app.stdout" 2>"${RUN_DIR}/app.stderr" &
echo $! >"${RUN_DIR}/app.pid"
wait_http "${APP_URL}/health"
echo "PID=$(cat "${RUN_DIR}/app.pid")"
echo "URL=${APP_URL}"
