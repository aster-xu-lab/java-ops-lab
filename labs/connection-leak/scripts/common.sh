#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN_DIR="${ROOT_DIR}/.run"
OUT_DIR="${ROOT_DIR}/out"
CLASSES_DIR="${OUT_DIR}/classes"
EVIDENCE_DIR="${ROOT_DIR}/evidence"
VERIFIED_DIR="${EVIDENCE_DIR}/verified"
APP_PORT="${APP_PORT:-19180}"
APP_URL="${APP_URL:-http://127.0.0.1:${APP_PORT}}"

mkdir -p "${RUN_DIR}" "${OUT_DIR}" "${CLASSES_DIR}" "${EVIDENCE_DIR}" "${VERIFIED_DIR}"

need_jdk() {
  command -v java >/dev/null || { echo "需要 java"; exit 1; }
  command -v javac >/dev/null || { echo "需要 javac"; exit 1; }
  command -v jstack >/dev/null || { echo "需要 jstack"; exit 1; }
  command -v curl >/dev/null || { echo "需要 curl"; exit 1; }
}

compile_lab() {
  need_jdk
  mkdir -p "${CLASSES_DIR}"
  javac -encoding UTF-8 -d "${CLASSES_DIR}" \
    "${ROOT_DIR}/src/lab/leak/SimpleConnectionPool.java" \
    "${ROOT_DIR}/src/lab/leak/LeakApp.java"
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
  echo "服务未就绪: ${url}" >&2
  return 1
}

stop_app() {
  if [[ -f "${RUN_DIR}/app.pid" ]]; then
    local pid
    pid="$(cat "${RUN_DIR}/app.pid")"
    if kill -0 "${pid}" 2>/dev/null; then
      kill "${pid}" 2>/dev/null || true
      local i
      for ((i = 1; i <= 30; i++)); do
        kill -0 "${pid}" 2>/dev/null || break
        sleep 0.1
      done
      kill -9 "${pid}" 2>/dev/null || true
    fi
    rm -f "${RUN_DIR}/app.pid"
  fi
}
