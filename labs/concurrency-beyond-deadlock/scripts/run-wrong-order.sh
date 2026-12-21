#!/usr/bin/env bash
# 启动错误锁顺序演示。默认 wrong；传入 ordered 可跑对照。
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"
compile_lab
MODE="${1:-wrong}"
PIDFILE="${RUN_DIR}/wrong-order.pid"
if [[ "${MODE}" == "ordered" ]]; then
  PIDFILE="${RUN_DIR}/ordered.pid"
fi
stop_pidfile "${PIDFILE}"
STATUS="${RUN_DIR}/lock-order-${MODE}-status.txt"
rm -f "${STATUS}"
java -cp "${CLASSES_DIR}" lab.concurrency.WrongLockOrderDemo "${STATUS}" "${MODE}" 80 \
  >"${RUN_DIR}/lock-order-${MODE}.stdout" 2>"${RUN_DIR}/lock-order-${MODE}.stderr" &
echo $! >"${PIDFILE}"
wait_file "${STATUS}"
echo "PID=$(cat "${PIDFILE}")"
echo "MODE=${MODE}"
echo "STATUS=${STATUS}"
echo "打栈: jstack \$(cat ${PIDFILE})"
