#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

need_redis
stop_sentinel_group
rm -rf "${RUN_DIR}/sentinel"
mkdir -p "${RUN_DIR}/sentinel/master" "${RUN_DIR}/sentinel/replica"

redis-server \
  --port "${MASTER_PORT}" \
  --bind 127.0.0.1 \
  --daemonize yes \
  --dir "${RUN_DIR}/sentinel/master" \
  --pidfile "${RUN_DIR}/sentinel/master/redis.pid" \
  --logfile "${RUN_DIR}/sentinel/master/redis.log" \
  --save "" \
  --appendonly no
wait_redis 127.0.0.1 "${MASTER_PORT}"

redis-server \
  --port "${REPLICA_PORT}" \
  --bind 127.0.0.1 \
  --daemonize yes \
  --dir "${RUN_DIR}/sentinel/replica" \
  --pidfile "${RUN_DIR}/sentinel/replica/redis.pid" \
  --logfile "${RUN_DIR}/sentinel/replica/redis.log" \
  --save "" \
  --appendonly no \
  --replicaof 127.0.0.1 "${MASTER_PORT}"
wait_redis 127.0.0.1 "${REPLICA_PORT}"

ok=0
for _ in $(seq 1 50); do
  link="$(redis-cli -h 127.0.0.1 -p "${REPLICA_PORT}" info replication | awk -F: '/^master_link_status:/{gsub("\r","",$2); print $2}')"
  role="$(redis-cli -h 127.0.0.1 -p "${REPLICA_PORT}" info replication | awk -F: '/^role:/{gsub("\r","",$2); print $2}')"
  if [[ "${role}" == "slave" && "${link}" == "up" ]]; then
    ok=1
    break
  fi
  sleep 0.1
done
if [[ "${ok}" -ne 1 ]]; then
  echo "从节点复制链路未就绪" >&2
  redis-cli -h 127.0.0.1 -p "${REPLICA_PORT}" info replication >&2 || true
  exit 1
fi

local_port=""
for local_port in "${SENTINEL_PORTS[@]}"; do
  mkdir -p "${RUN_DIR}/sentinel/${local_port}"
  cat >"${RUN_DIR}/sentinel/${local_port}/sentinel.conf" <<EOF
port ${local_port}
bind 127.0.0.1
daemonize yes
pidfile ${RUN_DIR}/sentinel/${local_port}/sentinel.pid
logfile ${RUN_DIR}/sentinel/${local_port}/sentinel.log
dir ${RUN_DIR}/sentinel/${local_port}
sentinel monitor ${MASTER_NAME} 127.0.0.1 ${MASTER_PORT} 2
sentinel down-after-milliseconds ${MASTER_NAME} 2000
sentinel failover-timeout ${MASTER_NAME} 10000
sentinel parallel-syncs ${MASTER_NAME} 1
EOF
  redis-server "${RUN_DIR}/sentinel/${local_port}/sentinel.conf" --sentinel
  wait_redis 127.0.0.1 "${local_port}"
done

ok=0
for _ in $(seq 1 40); do
  others="$(sentinel_field 27201 num-other-sentinels || true)"
  flags="$(sentinel_field 27201 flags || true)"
  if [[ "${others}" == "2" && "${flags}" == "master" ]]; then
    ok=1
    break
  fi
  sleep 0.25
done
if [[ "${ok}" -ne 1 ]]; then
  echo "Sentinel 互相发现未完成 others=$(sentinel_field 27201 num-other-sentinels || true)" >&2
  redis-cli -h 127.0.0.1 -p 27201 sentinel master "${MASTER_NAME}" >&2 || true
  exit 1
fi

echo "sentinel ready master=${MASTER_PORT} replica=${REPLICA_PORT} sentinels=${SENTINEL_PORTS[*]}"
