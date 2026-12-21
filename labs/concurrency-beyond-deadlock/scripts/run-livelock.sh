#!/usr/bin/env bash
# 启动活锁演示，打印状态文件路径和 PID，便于另开终端打 jstack。
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"
compile_lab
stop_pidfile "${RUN_DIR}/livelock.pid"
STATUS="${RUN_DIR}/livelock-status.txt"
rm -f "${STATUS}"
java -cp "${CLASSES_DIR}" lab.concurrency.LivelockDemo "${STATUS}" \
  >"${RUN_DIR}/livelock.stdout" 2>"${RUN_DIR}/livelock.stderr" &
echo $! >"${RUN_DIR}/livelock.pid"
wait_file "${STATUS}"
echo "PID=$(cat "${RUN_DIR}/livelock.pid")"
echo "STATUS=${STATUS}"
echo "打栈: jstack \$(cat ${RUN_DIR}/livelock.pid)"
echo "停止: kill \$(cat ${RUN_DIR}/livelock.pid)"
