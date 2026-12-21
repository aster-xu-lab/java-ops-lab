#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

need_redis
if ! sudo -n true 2>/dev/null; then
  echo "需要免密 sudo 才能添加回环地址和 iptables 规则" >&2
  exit 1
fi
ensure_min_ip
stop_partition_cluster
rm -rf "${RUN_DIR}/partition"
mkdir -p "${RUN_DIR}/partition"

start_node() {
  local host="$1"
  local port="$2"
  mkdir -p "${RUN_DIR}/partition/${port}"
  redis-server \
    --port "${port}" \
    --bind "${host}" \
    --daemonize yes \
    --dir "${RUN_DIR}/partition/${port}" \
    --pidfile "${RUN_DIR}/partition/${port}/redis.pid" \
    --logfile "${RUN_DIR}/partition/${port}/redis.log" \
    --save "" \
    --appendonly no \
    --protected-mode no \
    --cluster-enabled yes \
    --cluster-config-file nodes.conf \
    --cluster-node-timeout 2000 \
    --cluster-announce-ip "${host}" \
    --cluster-announce-port "${port}" \
    --cluster-announce-bus-port "1${port}"
  wait_redis "${host}" "${port}"
}

start_node "${MAJ_IP}" 7401
start_node "${MAJ_IP}" 7402
start_node "${MIN_IP}" 7403
start_node "${MAJ_IP}" 7404
start_node "${MAJ_IP}" 7405
start_node "${MIN_IP}" 7406

redis-cli -h "${MAJ_IP}" -p 7401 cluster meet "${MAJ_IP}" 7402 >/dev/null
redis-cli -h "${MAJ_IP}" -p 7401 cluster meet "${MIN_IP}" 7403 >/dev/null
redis-cli -h "${MAJ_IP}" -p 7401 cluster meet "${MAJ_IP}" 7404 >/dev/null
redis-cli -h "${MAJ_IP}" -p 7401 cluster meet "${MAJ_IP}" 7405 >/dev/null
redis-cli -h "${MAJ_IP}" -p 7401 cluster meet "${MIN_IP}" 7406 >/dev/null
sleep 1

redis-cli -h "${MAJ_IP}" -p 7401 cluster addslotsrange 0 5460 >/dev/null
redis-cli -h "${MAJ_IP}" -p 7402 cluster addslotsrange 5461 10922 >/dev/null
redis-cli -h "${MIN_IP}" -p 7403 cluster addslotsrange 10923 16383 >/dev/null

ok_meet=0
for _ in $(seq 1 40); do
  known="$(redis-cli -h "${MAJ_IP}" -p 7401 cluster info 2>/dev/null | awk -F: '/cluster_known_nodes/{gsub("\r","",$2); print $2}')"
  if [[ "${known}" == "6" ]]; then
    ok_meet=1
    break
  fi
  sleep 0.25
done
if [[ "${ok_meet}" -ne 1 ]]; then
  echo "分区用 Cluster 节点互相发现未完成" >&2
  redis-cli -h "${MAJ_IP}" -p 7401 cluster nodes || true
  exit 1
fi

id1="$(redis-cli -h "${MAJ_IP}" -p 7401 cluster myid)"
id2="$(redis-cli -h "${MAJ_IP}" -p 7402 cluster myid)"
id3="$(redis-cli -h "${MIN_IP}" -p 7403 cluster myid)"

replicate_until_slave() {
  local host="$1"
  local port="$2"
  local master_id="$3"
  local i role
  for ((i = 1; i <= 40; i++)); do
    redis-cli -h "${host}" -p "${port}" cluster replicate "${master_id}" >/dev/null 2>&1 || true
    role="$(redis-cli -h "${host}" -p "${port}" info replication 2>/dev/null | awk -F: '/^role:/{gsub("\r","",$2); print $2}')"
    if [[ "${role}" == "slave" ]]; then
      return 0
    fi
    sleep 0.25
  done
  echo "节点 ${host}:${port} 未能成为从节点" >&2
  return 1
}

replicate_until_slave "${MAJ_IP}" 7404 "${id1}"
replicate_until_slave "${MAJ_IP}" 7405 "${id2}"
replicate_until_slave "${MIN_IP}" 7406 "${id3}"

ok=0
for _ in $(seq 1 80); do
  state="$(redis-cli -h "${MAJ_IP}" -p 7401 cluster info 2>/dev/null | awk -F: '/cluster_state/{gsub("\r","",$2); print $2}')"
  nodes="$(redis-cli -h "${MAJ_IP}" -p 7401 cluster nodes 2>/dev/null || true)"
  masters="$(printf '%s\n' "${nodes}" | awk '$3 ~ /master/ && $3 !~ /fail/ {c++} END{print c+0}')"
  slaves="$(printf '%s\n' "${nodes}" | awk '$3 ~ /slave/ {c++} END{print c+0}')"
  if [[ "${state}" == "ok" && "${masters}" -eq 3 && "${slaves}" -eq 3 ]]; then
    ok=1
    break
  fi
  sleep 0.25
done
if [[ "${ok}" -ne 1 ]]; then
  echo "分区用 Cluster 未稳定" >&2
  redis-cli -h "${MAJ_IP}" -p 7401 cluster info || true
  redis-cli -h "${MAJ_IP}" -p 7401 cluster nodes || true
  exit 1
fi

echo "partition cluster ready maj=${MAJ_IP} min=${MIN_IP}"
redis-cli -h "${MAJ_IP}" -p 7401 cluster nodes
