#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

need_redis
stop_cluster
rm -rf "${RUN_DIR}/cluster"
mkdir -p "${RUN_DIR}/cluster"

port=""
for port in "${CLUSTER_PORTS[@]}"; do
  mkdir -p "${RUN_DIR}/cluster/${port}"
  redis-server \
    --port "${port}" \
    --bind 127.0.0.1 \
    --daemonize yes \
    --dir "${RUN_DIR}/cluster/${port}" \
    --dbfilename dump.rdb \
    --appendonly no \
    --pidfile "${RUN_DIR}/cluster/${port}/redis.pid" \
    --logfile "${RUN_DIR}/cluster/${port}/redis.log" \
    --save "" \
    --cluster-enabled yes \
    --cluster-config-file nodes.conf \
    --cluster-node-timeout 3000 \
    --cluster-announce-ip 127.0.0.1 \
    --cluster-announce-port "${port}" \
    --cluster-announce-bus-port "1${port}"
  wait_redis "${port}"
done

redis-cli --cluster create \
  127.0.0.1:7101 127.0.0.1:7102 127.0.0.1:7103 \
  127.0.0.1:7104 127.0.0.1:7105 127.0.0.1:7106 \
  --cluster-replicas 1 --cluster-yes

ok=0
for _ in $(seq 1 80); do
  state="$(cluster_state || true)"
  nodes="$(redis-cli -h 127.0.0.1 -p 7101 cluster nodes 2>/dev/null || true)"
  masters="$(printf '%s\n' "${nodes}" | awk '$3 ~ /master/ && $3 !~ /fail/ {c++} END{print c+0}')"
  slaves="$(printf '%s\n' "${nodes}" | awk '$3 ~ /slave/ {c++} END{print c+0}')"
  links_up=1
  for port in 7104 7105 7106; do
    link="$(redis-cli -h 127.0.0.1 -p "${port}" info replication 2>/dev/null | awk -F: '/^master_link_status:/{gsub("\r","",$2); print $2}')"
    role="$(redis-cli -h 127.0.0.1 -p "${port}" info replication 2>/dev/null | awk -F: '/^role:/{gsub("\r","",$2); print $2}')"
    if [[ "${role}" != "slave" || "${link}" != "up" ]]; then
      links_up=0
    fi
  done
  if [[ "${state}" == "ok" && "${masters}" -eq 3 && "${slaves}" -eq 3 && "${links_up}" -eq 1 ]]; then
    ok=1
    break
  fi
  sleep 0.25
done
if [[ "${ok}" -ne 1 ]]; then
  echo "集群未稳定：state=$(cluster_state || true)" >&2
  redis-cli -h 127.0.0.1 -p 7101 cluster info || true
  redis-cli -h 127.0.0.1 -p 7101 cluster nodes || true
  exit 1
fi

echo "cluster ready ports=${CLUSTER_PORTS[*]}"
redis-cli -h 127.0.0.1 -p 7101 cluster nodes
