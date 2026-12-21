#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN_DIR="${ROOT_DIR}/.run"
OUT_DIR="${ROOT_DIR}/out"
EVIDENCE_DIR="${ROOT_DIR}/evidence"
VERIFIED_DIR="${EVIDENCE_DIR}/verified"

MASTER_NAME="${MASTER_NAME:-mymaster}"
MASTER_PORT="${MASTER_PORT:-7201}"
REPLICA_PORT="${REPLICA_PORT:-7202}"
SENTINEL_PORTS=(27201 27202 27203)
STANDALONE_PORT="${STANDALONE_PORT:-7210}"
MIGRATE_PORTS=(7301 7302 7303 7304 7305 7306)
PARTITION_MASTER_PORTS=(7401 7402 7403)
PARTITION_REPLICA_PORTS=(7404 7405 7406)
MAJ_IP="127.0.0.1"
MIN_IP="127.0.0.2"
SENTINEL_KEY="${SENTINEL_KEY:-sentinel:probe}"

mkdir -p "${RUN_DIR}" "${OUT_DIR}" "${EVIDENCE_DIR}" "${VERIFIED_DIR}"

need_jdk() {
  command -v java >/dev/null || { echo "需要 java"; exit 1; }
  command -v javac >/dev/null || { echo "需要 javac"; exit 1; }
  command -v mvn >/dev/null || { echo "需要 mvn"; exit 1; }
  command -v python3 >/dev/null || { echo "需要 python3"; exit 1; }
}

need_redis() {
  command -v redis-server >/dev/null || { echo "需要 redis-server"; exit 1; }
  command -v redis-cli >/dev/null || { echo "需要 redis-cli"; exit 1; }
}

compile_lab() {
  need_jdk
  (cd "${ROOT_DIR}" && mvn -q -DskipTests package)
  CLASSPATH_FILE="${OUT_DIR}/classpath.txt"
  (cd "${ROOT_DIR}" && mvn -q -DincludeScope=runtime dependency:build-classpath -Dmdep.outputFile="${CLASSPATH_FILE}")
  LAB_CP="${ROOT_DIR}/target/classes:$(cat "${CLASSPATH_FILE}")"
}

wait_redis() {
  local host="$1"
  local port="$2"
  local tries="${3:-50}"
  local i
  for ((i = 1; i <= tries; i++)); do
    if timeout 1 redis-cli -h "${host}" -p "${port}" ping 2>/dev/null | grep -q PONG; then
      return 0
    fi
    sleep 0.1
  done
  echo "Redis 未就绪: ${host}:${port}" >&2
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

redis_shutdown() {
  local host="$1"
  local port="$2"
  if timeout 1 redis-cli -h "${host}" -p "${port}" ping >/dev/null 2>&1; then
    timeout 1 redis-cli -h "${host}" -p "${port}" shutdown nosave >/dev/null 2>&1 || true
  fi
}

stop_standalone() {
  redis_shutdown 127.0.0.1 "${STANDALONE_PORT}"
  stop_pidfile "${RUN_DIR}/standalone/redis.pid"
}

stop_sentinel_group() {
  local port
  for port in "${SENTINEL_PORTS[@]}"; do
    redis_shutdown 127.0.0.1 "${port}"
    stop_pidfile "${RUN_DIR}/sentinel/${port}/sentinel.pid"
  done
  redis_shutdown 127.0.0.1 "${MASTER_PORT}"
  redis_shutdown 127.0.0.1 "${REPLICA_PORT}"
  stop_pidfile "${RUN_DIR}/sentinel/master/redis.pid"
  stop_pidfile "${RUN_DIR}/sentinel/replica/redis.pid"
}

stop_migrate_cluster() {
  local port
  for port in "${MIGRATE_PORTS[@]}"; do
    redis_shutdown 127.0.0.1 "${port}"
    stop_pidfile "${RUN_DIR}/migrate/${port}/redis.pid"
  done
}

partition_host() {
  local port="$1"
  if [[ "${port}" == "7403" || "${port}" == "7406" ]]; then
    echo "${MIN_IP}"
  else
    echo "${MAJ_IP}"
  fi
}

clear_partition_rules() {
  if command -v iptables >/dev/null && sudo -n true 2>/dev/null; then
    sudo iptables -D INPUT -s "${MAJ_IP}" -d "${MIN_IP}" -j DROP >/dev/null 2>&1 || true
    sudo iptables -D INPUT -s "${MIN_IP}" -d "${MAJ_IP}" -j DROP >/dev/null 2>&1 || true
    sudo iptables -D OUTPUT -s "${MAJ_IP}" -d "${MIN_IP}" -j DROP >/dev/null 2>&1 || true
    sudo iptables -D OUTPUT -s "${MIN_IP}" -d "${MAJ_IP}" -j DROP >/dev/null 2>&1 || true
  fi
}

stop_partition_cluster() {
  clear_partition_rules
  local port host
  for port in "${PARTITION_MASTER_PORTS[@]}" "${PARTITION_REPLICA_PORTS[@]}"; do
    host="$(partition_host "${port}")"
    redis_shutdown "${host}" "${port}"
    stop_pidfile "${RUN_DIR}/partition/${port}/redis.pid"
  done
}

sentinel_field() {
  local port="$1"
  local field="$2"
  redis-cli -h 127.0.0.1 -p "${port}" sentinel master "${MASTER_NAME}" | paste - - | awk -v f="${field}" '$1==f {print $2}'
}

ensure_min_ip() {
  if ! ip -4 addr show lo | grep -q "inet ${MIN_IP}/"; then
    sudo ip addr add "${MIN_IP}/8" dev lo
  fi
}
