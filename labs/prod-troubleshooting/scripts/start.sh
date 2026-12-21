#!/usr/bin/env bash
# 启动 inventory-mock + order-app（实例 A）。可选 START_B=1 同时拉起实例 B。
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

HEAP="${HEAP:-384m}"
GC_LOG="${GC_LOG:-${RUN_DIR}/gc-a.log}"
DELAY_MS="${DELAY_MS:-0}"
GC_ALGO="${GC_ALGO:-g1}"

ensure_built
"${SCRIPT_DIR}/cleanup.sh" >/dev/null 2>&1 || true

PORT="${INVENTORY_PORT}" DELAY_MS="${DELAY_MS}" \
  java -jar "${ROOT_DIR}/inventory-mock/target/inventory-mock-1.0.0.jar" \
  >"${RUN_DIR}/inventory.log" 2>&1 &
echo $! >"${RUN_DIR}/inventory.pid"

JAVA_OPTS=(
  "-Xms${HEAP}"
  "-Xmx${HEAP}"
  "-XX:+HeapDumpOnOutOfMemoryError"
  "-XX:HeapDumpPath=${RUN_DIR}/heap-a.hprof"
  "-Xlog:gc*:file=${GC_LOG}:time,uptime,level,tags"
)
if [[ "${GC_ALGO}" == "serial" ]]; then
  JAVA_OPTS+=("-XX:+UseSerialGC")
fi

PORT="${APP_PORT}" MANAGEMENT_PORT="${MANAGEMENT_PORT}" INSTANCE_ID=a \
  INVENTORY_BASE_URL="http://127.0.0.1:${INVENTORY_PORT}" \
  INVENTORY_READ_TIMEOUT="${INVENTORY_READ_TIMEOUT:-8s}" \
  HIKARI_MAX="${HIKARI_MAX:-2}" \
  java "${JAVA_OPTS[@]}" -jar "${ROOT_DIR}/order-app/target/order-app-1.0.0.jar" \
  >"${RUN_DIR}/order-app.log" 2>&1 &
echo $! >"${RUN_DIR}/order-app.pid"

if [[ "${START_B:-0}" == "1" ]]; then
  PORT="${APP_B_PORT}" MANAGEMENT_PORT="${MANAGEMENT_B_PORT}" INSTANCE_ID=b \
    INVENTORY_BASE_URL="http://127.0.0.1:${INVENTORY_PORT}" \
    INVENTORY_READ_TIMEOUT="${INVENTORY_READ_TIMEOUT:-8s}" \
    HIKARI_MAX="${HIKARI_MAX:-2}" \
    java "-Xms${HEAP}" "-Xmx${HEAP}" \
      "-Xlog:gc*:file=${RUN_DIR}/gc-b.log:time,uptime,level,tags" \
      -jar "${ROOT_DIR}/order-app/target/order-app-1.0.0.jar" \
    >"${RUN_DIR}/order-app-b.log" 2>&1 &
  echo $! >"${RUN_DIR}/order-app-b.pid"
fi

wait_http "${INVENTORY_URL}/health" "inventory-mock" 40
wait_http "${MGMT_URL}/actuator/health" "order-app-a-mgmt" 120
wait_http "${APP_URL}/api/ok" "order-app-a" 30

if [[ "${START_B:-0}" == "1" ]]; then
  wait_http "${MGMT_B_URL}/actuator/health" "order-app-b-mgmt" 120
  wait_http "${APP_B_URL}/api/ok" "order-app-b" 30
fi

echo
echo "已启动："
echo "  inventory pid=$(cat "${RUN_DIR}/inventory.pid")  ${INVENTORY_URL}/health"
echo "  instance A pid=$(cat "${RUN_DIR}/order-app.pid")  ${APP_URL}/api/ok  mgmt ${MGMT_URL}"
if [[ "${START_B:-0}" == "1" ]]; then
  echo "  instance B pid=$(cat "${RUN_DIR}/order-app-b.pid")  ${APP_B_URL}/api/ok  mgmt ${MGMT_B_URL}"
fi
echo "  试调用: curl -s '${APP_URL}/api/ok'"
echo "清理: ${SCRIPT_DIR}/cleanup.sh"
