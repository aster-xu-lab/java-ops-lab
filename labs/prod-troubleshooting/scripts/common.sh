#!/usr/bin/env bash
# 公共变量：本 Lab 默认走本地 Java 进程（本仓库验证环境无 Docker）。
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN_DIR="${ROOT_DIR}/.run"
EVIDENCE_DIR="${ROOT_DIR}/evidence"
VERIFIED_DIR="${EVIDENCE_DIR}/verified"

APP_PORT="${APP_PORT:-18080}"
INVENTORY_PORT="${INVENTORY_PORT:-18081}"
MANAGEMENT_PORT="${MANAGEMENT_PORT:-18082}"
APP_B_PORT="${APP_B_PORT:-18090}"
MANAGEMENT_B_PORT="${MANAGEMENT_B_PORT:-18092}"

APP_URL="${APP_URL:-http://127.0.0.1:${APP_PORT}}"
INVENTORY_URL="${INVENTORY_URL:-http://127.0.0.1:${INVENTORY_PORT}}"
MGMT_URL="${MGMT_URL:-http://127.0.0.1:${MANAGEMENT_PORT}}"
APP_B_URL="${APP_B_URL:-http://127.0.0.1:${APP_B_PORT}}"
MGMT_B_URL="${MGMT_B_URL:-http://127.0.0.1:${MANAGEMENT_B_PORT}}"

mkdir -p "${RUN_DIR}" "${EVIDENCE_DIR}" "${VERIFIED_DIR}"

wait_http() {
  local url="$1"
  local name="$2"
  local tries="${3:-90}"
  local i
  for ((i = 1; i <= tries; i++)); do
    if curl -fsS --max-time 2 "${url}" >/dev/null 2>&1; then
      echo "[ok] ${name} ready: ${url}"
      return 0
    fi
    sleep 1
  done
  echo "[error] ${name} not ready after ${tries}s: ${url}" >&2
  return 1
}

find_pid() {
  local file="$1"
  if [[ -f "${file}" ]]; then
    local pid
    pid="$(cat "${file}")"
    if kill -0 "${pid}" 2>/dev/null; then
      echo "${pid}"
      return 0
    fi
  fi
  return 1
}

app_pid() {
  find_pid "${RUN_DIR}/order-app.pid"
}

app_b_pid() {
  find_pid "${RUN_DIR}/order-app-b.pid"
}

inventory_pid() {
  find_pid "${RUN_DIR}/inventory.pid"
}

metric_value() {
  local base="$1"
  local name="$2"
  curl -fsS --max-time 3 "${base}/actuator/metrics/${name}" \
    | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["measurements"][0]["value"])'
}

jstack_dump() {
  local pid="$1"
  local out="$2"
  if command -v jstack >/dev/null 2>&1; then
    jstack "${pid}" >"${out}"
  else
    jcmd "${pid}" Thread.print >"${out}"
  fi
}

java_bin() {
  command -v java
}

ensure_built() {
  command -v mvn >/dev/null || { echo "需要 Maven (mvn)" >&2; exit 1; }
  command -v java >/dev/null || { echo "需要 Java 21+" >&2; exit 1; }
  if [[ ! -f "${ROOT_DIR}/inventory-mock/target/inventory-mock-1.0.0.jar" ]]; then
    echo "[info] 构建 inventory-mock..."
    (cd "${ROOT_DIR}/inventory-mock" && mvn -q -DskipTests package)
  fi
  if [[ ! -f "${ROOT_DIR}/order-app/target/order-app-1.0.0.jar" ]]; then
    echo "[info] 构建 order-app..."
    (cd "${ROOT_DIR}/order-app" && mvn -q -DskipTests package)
  fi
}

stop_pidfile() {
  local file="$1"
  if [[ -f "${file}" ]]; then
    local pid
    pid="$(cat "${file}")"
    kill "${pid}" 2>/dev/null || true
    for _ in 1 2 3 4 5; do
      kill -0 "${pid}" 2>/dev/null || break
      sleep 0.4
    done
    kill -9 "${pid}" 2>/dev/null || true
    rm -f "${file}"
  fi
}
