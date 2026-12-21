#!/usr/bin/env bash
# 手工复现：先打满泄漏，再观察正常接口失败，最后 reset 恢复。
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

if [[ ! -f "${RUN_DIR}/app.pid" ]] || ! kill -0 "$(cat "${RUN_DIR}/app.pid")" 2>/dev/null; then
  "$(cd "$(dirname "$0")" && pwd)/start.sh"
fi

echo "== 初始池状态 =="
curl -sS "${APP_URL}/api/pool"; echo
echo "== 正常借还 =="
curl -sS "${APP_URL}/api/ok"; echo
echo "== 连续泄漏 3 次（池大小=3） =="
curl -sS "${APP_URL}/api/leak"; echo
curl -sS "${APP_URL}/api/leak"; echo
curl -sS "${APP_URL}/api/leak"; echo
echo "== 泄漏后的池状态 =="
curl -sS "${APP_URL}/api/pool"; echo
echo "== 再访问正常接口，预期 503 =="
curl -sS -w "\nHTTP %{http_code}\n" "${APP_URL}/api/ok" || true
echo "== 并发等待时打 jstack =="
curl -sS --max-time 3 "${APP_URL}/api/ok" >/dev/null &
sleep 0.3
jstack "$(cat "${RUN_DIR}/app.pid")" | sed -n '/leak-http-/,/^$/p' | head -n 80
wait || true
echo "== reset 归还泄漏连接 =="
curl -sS "${APP_URL}/api/reset"; echo
curl -sS "${APP_URL}/api/pool"; echo
curl -sS "${APP_URL}/api/ok"; echo
