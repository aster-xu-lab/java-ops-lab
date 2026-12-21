#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

need_redis
stop_migrate_cluster
rm -rf "${RUN_DIR}/migrate"
mkdir -p "${RUN_DIR}/migrate"

port=""
for port in "${MIGRATE_PORTS[@]}"; do
  mkdir -p "${RUN_DIR}/migrate/${port}"
  redis-server \
    --port "${port}" \
    --bind 127.0.0.1 \
    --daemonize yes \
    --dir "${RUN_DIR}/migrate/${port}" \
    --dbfilename dump.rdb \
    --appendonly no \
    --pidfile "${RUN_DIR}/migrate/${port}/redis.pid" \
    --logfile "${RUN_DIR}/migrate/${port}/redis.log" \
    --save "" \
    --cluster-enabled yes \
    --cluster-config-file nodes.conf \
    --cluster-node-timeout 3000 \
    --cluster-announce-ip 127.0.0.1 \
    --cluster-announce-port "${port}" \
    --cluster-announce-bus-port "1${port}"
  wait_redis 127.0.0.1 "${port}"
done

redis-cli --cluster create \
  127.0.0.1:7301 127.0.0.1:7302 127.0.0.1:7303 \
  127.0.0.1:7304 127.0.0.1:7305 127.0.0.1:7306 \
  --cluster-replicas 1 --cluster-yes

ok=0
for _ in $(seq 1 80); do
  state="$(redis-cli -h 127.0.0.1 -p 7301 cluster info 2>/dev/null | awk -F: '/cluster_state/{gsub("\r","",$2); print $2}')"
  nodes="$(redis-cli -h 127.0.0.1 -p 7301 cluster nodes 2>/dev/null || true)"
  masters="$(printf '%s\n' "${nodes}" | awk '$3 ~ /master/ && $3 !~ /fail/ {c++} END{print c+0}')"
  slaves="$(printf '%s\n' "${nodes}" | awk '$3 ~ /slave/ {c++} END{print c+0}')"
  if [[ "${state}" == "ok" && "${masters}" -eq 3 && "${slaves}" -eq 3 ]]; then
    ok=1
    break
  fi
  sleep 0.25
done
if [[ "${ok}" -ne 1 ]]; then
  echo "迁移用 Cluster 未稳定" >&2
  redis-cli -h 127.0.0.1 -p 7301 cluster info || true
  exit 1
fi

echo "migrate cluster ready ports=${MIGRATE_PORTS[*]}"
