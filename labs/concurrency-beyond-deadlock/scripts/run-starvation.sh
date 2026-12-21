#!/usr/bin/env bash
# 启动线程饥饿演示。
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"
compile_lab
stop_pidfile "${RUN_DIR}/starvation.pid"
STATUS="${RUN_DIR}/starvation-status.txt"
rm -f "${STATUS}"
java -cp "${CLASSES_DIR}" lab.concurrency.StarvationDemo "${STATUS}" 4 \
  >"${RUN_DIR}/starvation.stdout" 2>"${RUN_DIR}/starvation.stderr" &
echo $! >"${RUN_DIR}/starvation.pid"
wait_file "${STATUS}"
echo "PID=$(cat "${RUN_DIR}/starvation.pid")"
echo "STATUS=${STATUS}"
echo "打栈: jstack \$(cat ${RUN_DIR}/starvation.pid)"
echo "停止: kill \$(cat ${RUN_DIR}/starvation.pid)"
