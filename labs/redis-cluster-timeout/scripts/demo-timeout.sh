#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

compile_lab
wait_redis "${STANDALONE_PORT}"

echo "== PING with timeouts =="
java -cp "${CLASSES_DIR}" lab.redis.TimeoutDemo ping 127.0.0.1 "${STANDALONE_PORT}" 500 500

echo "== connect timeout to blackhole 192.0.2.1:6379 =="
java -cp "${CLASSES_DIR}" lab.redis.TimeoutDemo connect-timeout 192.0.2.1 6379 400

echo "== read timeout: BLPOP 空列表，soTimeout=500ms =="
java -cp "${CLASSES_DIR}" lab.redis.TimeoutDemo read-timeout 127.0.0.1 "${STANDALONE_PORT}" 500 500 0
