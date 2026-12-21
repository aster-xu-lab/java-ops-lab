#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN_DIR="${ROOT_DIR}/.run"
OUT_DIR="${ROOT_DIR}/out"
CLASSES_DIR="${OUT_DIR}/classes"
EVIDENCE_DIR="${ROOT_DIR}/evidence"
VERIFIED_DIR="${EVIDENCE_DIR}/verified"

STANDALONE_PORT="${STANDALONE_PORT:-7110}"
APP_PORT="${APP_PORT:-18110}"
APP_URL="${APP_URL:-http://127.0.0.1:${APP_PORT}}"
CLUSTER_PORTS=(7101 7102 7103 7104 7105 7106)
CONNECT_TIMEOUT_MS="${CONNECT_TIMEOUT_MS:-500}"
SO_TIMEOUT_MS="${SO_TIMEOUT_MS:-0}"
WORKERS="${WORKERS:-2}"

mkdir -p "${RUN_DIR}" "${OUT_DIR}" "${CLASSES_DIR}" "${EVIDENCE_DIR}" "${VERIFIED_DIR}"

need_jdk() {
  command -v java >/dev/null || { echo "需要 java"; exit 1; }
  command -v javac >/dev/null || { echo "需要 javac"; exit 1; }
  command -v jstack >/dev/null || { echo "需要 jstack"; exit 1; }
  command -v curl >/dev/null || { echo "需要 curl"; exit 1; }
  command -v python3 >/dev/null || { echo "需要 python3"; exit 1; }
}

need_redis() {
  command -v redis-server >/dev/null || { echo "需要 redis-server"; exit 1; }
  command -v redis-cli >/dev/null || { echo "需要 redis-cli"; exit 1; }
}

compile_lab() {
  need_jdk
  mkdir -p "${CLASSES_DIR}"
  javac -encoding UTF-8 -d "${CLASSES_DIR}" \
    "${ROOT_DIR}/src/lab/redis/RespClient.java" \
    "${ROOT_DIR}/src/lab/redis/TimeoutDemo.java" \
    "${ROOT_DIR}/src/lab/redis/BizApp.java"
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

wait_redis() {
  local port="$1"
  local tries="${2:-50}"
  local i
  for ((i = 1; i <= tries; i++)); do
    if redis-cli -h 127.0.0.1 -p "${port}" ping 2>/dev/null | grep -q PONG; then
      return 0
    fi
    sleep 0.1
  done
  echo "Redis 未就绪: ${port}" >&2
  return 1
}

stop_pidfile() {
  local file="$1"
  if [[ -f "${file}" ]]; then
    local pid
    pid="$(cat "${file}")"
    if kill -0 "${pid}" 2>/dev/null; then
      kill "${pid}" 2>/dev/null || true
      local i
      for ((i = 1; i <= 30; i++)); do
        kill -0 "${pid}" 2>/dev/null || break
        sleep 0.1
      done
      kill -9 "${pid}" 2>/dev/null || true
    fi
    rm -f "${file}"
  fi
}

stop_app() {
  stop_pidfile "${RUN_DIR}/app.pid"
}

stop_standalone() {
  if redis-cli -h 127.0.0.1 -p "${STANDALONE_PORT}" ping >/dev/null 2>&1; then
    redis-cli -h 127.0.0.1 -p "${STANDALONE_PORT}" shutdown nosave >/dev/null 2>&1 || true
  fi
  stop_pidfile "${RUN_DIR}/standalone/redis.pid"
}

stop_cluster() {
  local port
  for port in "${CLUSTER_PORTS[@]}"; do
    if redis-cli -h 127.0.0.1 -p "${port}" ping >/dev/null 2>&1; then
      redis-cli -h 127.0.0.1 -p "${port}" shutdown nosave >/dev/null 2>&1 || true
    fi
    stop_pidfile "${RUN_DIR}/cluster/${port}/redis.pid"
  done
}

cluster_state() {
  redis-cli -h 127.0.0.1 -p 7101 cluster info 2>/dev/null | awk -F: '/cluster_state/{gsub("\r","",$2); print $2}'
}
