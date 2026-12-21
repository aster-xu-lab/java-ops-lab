#!/usr/bin/env bash
# 原地发布：停旧进程，换当前制品，再启动。回滚就是切回上一份不可变 JAR。
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

if [[ ! -f "${RELEASES_DIR}/1.0.0/app.jar" || ! -f "${RELEASES_DIR}/1.1.0/app.jar" ]]; then
  "$(cd "$(dirname "$0")" && pwd)/build.sh"
fi

echo "current" >"${RUN_DIR}/inplace-current.txt"
echo "1.0.0" >"${RUN_DIR}/current-version.txt"
rm -f "${RUN_DIR}/previous-version.txt"

start_jar "1.0.0" "${INPLACE_PORT}" "inplace" "${RUN_DIR}/inplace.pid" "${RUN_DIR}/inplace-1.0.0.log"
echo "deployed 1.0.0 -> $(curl -sS http://127.0.0.1:${INPLACE_PORT}/api/version)"

echo "1.0.0" >"${RUN_DIR}/previous-version.txt"
echo "1.1.0" >"${RUN_DIR}/current-version.txt"
start_jar "1.1.0" "${INPLACE_PORT}" "inplace" "${RUN_DIR}/inplace.pid" "${RUN_DIR}/inplace-1.1.0.log"
echo "deployed 1.1.0 -> $(curl -sS http://127.0.0.1:${INPLACE_PORT}/api/version)"

PREV="$(cat "${RUN_DIR}/previous-version.txt")"
echo "${PREV}" >"${RUN_DIR}/current-version.txt"
start_jar "${PREV}" "${INPLACE_PORT}" "inplace" "${RUN_DIR}/inplace.pid" "${RUN_DIR}/inplace-rollback.log"
echo "rollback ${PREV} -> $(curl -sS http://127.0.0.1:${INPLACE_PORT}/api/version)"
