#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

need_redis
stop_standalone
mkdir -p "${RUN_DIR}/standalone"
redis-server \
  --port "${STANDALONE_PORT}" \
  --bind 127.0.0.1 \
  --daemonize yes \
  --dir "${RUN_DIR}/standalone" \
  --dbfilename dump.rdb \
  --appendonly no \
  --pidfile "${RUN_DIR}/standalone/redis.pid" \
  --logfile "${RUN_DIR}/standalone/redis.log" \
  --save ""
wait_redis 127.0.0.1 "${STANDALONE_PORT}"
echo "standalone redis 127.0.0.1:${STANDALONE_PORT}"
