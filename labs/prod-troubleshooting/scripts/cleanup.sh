#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

stop_pidfile "${RUN_DIR}/order-app.pid"
stop_pidfile "${RUN_DIR}/order-app-b.pid"
stop_pidfile "${RUN_DIR}/inventory.pid"
stop_pidfile "${RUN_DIR}/oom.pid"

pkill -f 'inventory-mock-1.0.0.jar' 2>/dev/null || true
pkill -f 'order-app-1.0.0.jar' 2>/dev/null || true
sleep 0.5
pkill -9 -f 'inventory-mock-1.0.0.jar' 2>/dev/null || true
pkill -9 -f 'order-app-1.0.0.jar' 2>/dev/null || true

# 等端口释放
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if ! ss -lnt 2>/dev/null | grep -Eq ':18080|:18081|:18082|:18090|:18092'; then
    break
  fi
  sleep 0.3
done
echo "[ok] 已清理。日志在 ${RUN_DIR}/ ，证据在 ${EVIDENCE_DIR}/"
