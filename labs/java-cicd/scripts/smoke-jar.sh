#!/usr/bin/env bash
# 用 JAR 启动服务并做健康检查。默认 profile=dev，不依赖 Docker。
set -euo pipefail

JAR="${1:?用法: smoke-jar.sh <jar路径>}"
PORT="${PORT:-18080}"
PROFILE="${SPRING_PROFILES_ACTIVE:-dev}"
LOG="$(mktemp)"
PID=""

cleanup() {
  if [[ -n "${PID}" ]] && kill -0 "${PID}" 2>/dev/null; then
    kill "${PID}" 2>/dev/null || true
    wait "${PID}" 2>/dev/null || true
  fi
}
trap cleanup EXIT

if [[ ! -f "${JAR}" ]]; then
  echo "找不到 JAR: ${JAR}" >&2
  exit 1
fi

echo "启动 ${JAR} profile=${PROFILE} port=${PORT}"
java -jar "${JAR}" --server.port="${PORT}" --spring.profiles.active="${PROFILE}" >"${LOG}" 2>&1 &
PID=$!

for i in $(seq 1 40); do
  if curl -fsS "http://127.0.0.1:${PORT}/actuator/health/liveness" >/dev/null 2>&1; then
    break
  fi
  if ! kill -0 "${PID}" 2>/dev/null; then
    echo "进程提前退出，日志如下:" >&2
    cat "${LOG}" >&2
    exit 1
  fi
  sleep 1
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
"${SCRIPT_DIR}/health-check.sh" "http://127.0.0.1:${PORT}"
echo "冒烟通过"
