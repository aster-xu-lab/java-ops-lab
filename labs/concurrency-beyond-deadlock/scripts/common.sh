#!/usr/bin/env bash
# 并发实验公共函数：检查 JDK、编译、启停进程、打 jstack。
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN_DIR="${ROOT_DIR}/.run"
OUT_DIR="${ROOT_DIR}/out"
CLASSES_DIR="${OUT_DIR}/classes"
EVIDENCE_DIR="${ROOT_DIR}/evidence"
VERIFIED_DIR="${EVIDENCE_DIR}/verified"

mkdir -p "${RUN_DIR}" "${OUT_DIR}" "${CLASSES_DIR}" "${EVIDENCE_DIR}" "${VERIFIED_DIR}"

need_jdk() {
  command -v java >/dev/null || { echo "需要 java"; exit 1; }
  command -v javac >/dev/null || { echo "需要 javac（完整 JDK）"; exit 1; }
  command -v jstack >/dev/null || { echo "需要 jstack"; exit 1; }
}

compile_lab() {
  need_jdk
  mkdir -p "${CLASSES_DIR}"
  # shellcheck disable=SC2046
  javac -encoding UTF-8 -d "${CLASSES_DIR}" $(find "${ROOT_DIR}/src" -name '*.java' | sort)
}

stop_pidfile() {
  local pidfile="$1"
  if [[ -f "${pidfile}" ]]; then
    local pid
    pid="$(cat "${pidfile}")"
    if kill -0 "${pid}" 2>/dev/null; then
      kill "${pid}" 2>/dev/null || true
      local i
      for ((i = 1; i <= 20; i++)); do
        kill -0 "${pid}" 2>/dev/null || break
        sleep 0.1
      done
      kill -9 "${pid}" 2>/dev/null || true
    fi
    rm -f "${pidfile}"
  fi
}

cleanup_all() {
  stop_pidfile "${RUN_DIR}/livelock.pid"
  stop_pidfile "${RUN_DIR}/starvation.pid"
  stop_pidfile "${RUN_DIR}/wrong-order.pid"
  stop_pidfile "${RUN_DIR}/ordered.pid"
}

wait_file() {
  local path="$1"
  local tries="${2:-50}"
  local i
  for ((i = 1; i <= tries; i++)); do
    [[ -f "${path}" ]] && return 0
    sleep 0.1
  done
  echo "等待文件超时: ${path}" >&2
  return 1
}

dump_jstack() {
  local pid="$1"
  local dest="$2"
  jstack "${pid}" >"${dest}"
}
