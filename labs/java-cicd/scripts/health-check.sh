#!/usr/bin/env bash
# 对已启动实例做存活/就绪/版本检查。失败时非 0 退出，供流水线当门禁用。
set -euo pipefail

BASE_URL="${1:-http://127.0.0.1:8080}"

echo "== liveness ${BASE_URL}/actuator/health/liveness =="
curl -fsS "${BASE_URL}/actuator/health/liveness"
echo
echo "== readiness ${BASE_URL}/actuator/health/readiness =="
curl -fsS "${BASE_URL}/actuator/health/readiness"
echo
echo "== version ${BASE_URL}/api/version =="
curl -fsS "${BASE_URL}/api/version"
echo
