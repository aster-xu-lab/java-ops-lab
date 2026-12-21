#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN_DIR="${ROOT_DIR}/.run"
OUT_DIR="${ROOT_DIR}/out"
RELEASES_DIR="${RUN_DIR}/releases"
EVIDENCE_DIR="${ROOT_DIR}/evidence"
VERIFIED_DIR="${EVIDENCE_DIR}/verified"

INPLACE_PORT="${INPLACE_PORT:-19280}"
BLUE_PORT="${BLUE_PORT:-19281}"
GREEN_PORT="${GREEN_PORT:-19282}"
ROLL_A_PORT="${ROLL_A_PORT:-19283}"
ROLL_B_PORT="${ROLL_B_PORT:-19284}"
BG_PROXY_PORT="${BG_PROXY_PORT:-19270}"
ROLL_PROXY_PORT="${ROLL_PROXY_PORT:-19271}"

mkdir -p "${RUN_DIR}" "${OUT_DIR}" "${RELEASES_DIR}" "${EVIDENCE_DIR}" "${VERIFIED_DIR}"

need_jdk() {
  command -v java >/dev/null || { echo "需要 java"; exit 1; }
  command -v javac >/dev/null || { echo "需要 javac"; exit 1; }
  command -v jar >/dev/null || { echo "需要 jar"; exit 1; }
  command -v curl >/dev/null || { echo "需要 curl"; exit 1; }
}

wait_http() {
  local url="$1"
  local tries="${2:-50}"
  local i
  for ((i = 1; i <= tries; i++)); do
    if curl -fsS --max-time 1 "${url}" >/dev/null 2>&1; then
      return 0
    fi
    sleep 0.1
  done
  echo "未就绪: ${url}" >&2
  return 1
}

stop_pidfile() {
  local pidfile="$1"
  if [[ -f "${pidfile}" ]]; then
    local pid
    pid="$(cat "${pidfile}")"
    if kill -0 "${pid}" 2>/dev/null; then
      kill "${pid}" 2>/dev/null || true
      local i
      for ((i = 1; i <= 30; i++)); do
        kill -0 "${pid}" 2>/dev/null || break
        sleep 0.1
      done
      kill -9 "${pid}" 2>/dev/null || true
    fi
    rm -f "${pidfile}"
  fi
}

cleanup_all() {
  stop_pidfile "${RUN_DIR}/inplace.pid"
  stop_pidfile "${RUN_DIR}/blue.pid"
  stop_pidfile "${RUN_DIR}/green.pid"
  stop_pidfile "${RUN_DIR}/roll-a.pid"
  stop_pidfile "${RUN_DIR}/roll-b.pid"
  stop_pidfile "${RUN_DIR}/bg-proxy.pid"
  stop_pidfile "${RUN_DIR}/roll-proxy.pid"
}

start_jar() {
  local version="$1"
  local port="$2"
  local instance="$3"
  local pidfile="$4"
  local logfile="$5"
  stop_pidfile "${pidfile}"
  java -jar "${RELEASES_DIR}/${version}/app.jar" "${port}" "${instance}" \
    >"${logfile}" 2>&1 &
  echo $! >"${pidfile}"
  wait_http "http://127.0.0.1:${port}/health"
}

version_of() {
  local url="$1"
  curl -fsS --max-time 2 "${url}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["version"])'
}
