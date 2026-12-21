#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

PASS=0
FAIL=0
REPORT="${VERIFIED_DIR}/verify-report.txt"
: >"${REPORT}"

log() { echo "$*" | tee -a "${REPORT}"; }
pass() { PASS=$((PASS + 1)); log "PASS: $*"; }
fail() { FAIL=$((FAIL + 1)); log "FAIL: $*"; }

cleanup_all() {
  stop_app || true
  stop_standalone || true
  stop_cluster || true
}

trap cleanup_all EXIT

need_jdk
need_redis
compile_lab
cleanup_all

log "== 环境 =="
java -version 2>&1 | tee -a "${REPORT}"
redis-server --version | tee -a "${REPORT}"
redis-cli --version | tee -a "${REPORT}"
log "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"

log "== C1 启动 3 主 3 从 Cluster =="
"$(cd "$(dirname "$0")" && pwd)/start-cluster.sh" | tee "${VERIFIED_DIR}/c1-cluster-create.txt"
redis-cli -h 127.0.0.1 -p 7101 cluster info >"${VERIFIED_DIR}/c1-cluster-info.txt"
redis-cli -h 127.0.0.1 -p 7101 cluster nodes >"${VERIFIED_DIR}/c1-cluster-nodes.txt"
STATE="$(cluster_state || true)"
MASTER_COUNT="$(awk '$3 ~ /master/ && $3 !~ /fail/ {c++} END{print c+0}' "${VERIFIED_DIR}/c1-cluster-nodes.txt")"
SLAVE_COUNT="$(awk '$3 ~ /slave/ {c++} END{print c+0}' "${VERIFIED_DIR}/c1-cluster-nodes.txt")"
SLOT_OK=0
grep -q 'cluster_slots_assigned:16384' "${VERIFIED_DIR}/c1-cluster-info.txt" && SLOT_OK=1 || true
log "cluster_state=${STATE} masters=${MASTER_COUNT} slaves=${SLAVE_COUNT} slotsAssigned=${SLOT_OK}"
if [[ "${STATE}" == "ok" && "${MASTER_COUNT}" -ge 3 && "${SLAVE_COUNT}" -ge 3 && "${SLOT_OK}" -eq 1 ]]; then
  pass "Cluster 为 ok，至少 3 主 3 从，16384 槽已分配"
else
  fail "Cluster 拓扑不符合预期 state=${STATE} masters=${MASTER_COUNT} slaves=${SLAVE_COUNT}"
fi

log "== C2 槽位、MOVED 与 hash tag =="
KEY="user:1001"
SLOT="$(redis-cli -h 127.0.0.1 -p 7101 cluster keyslot "${KEY}")"
TAG1="$(redis-cli -h 127.0.0.1 -p 7101 cluster keyslot '{user}:1')"
TAG2="$(redis-cli -h 127.0.0.1 -p 7101 cluster keyslot '{user}:2')"
{
  echo "key=${KEY} slot=${SLOT}"
  echo "hashtag {user}:1 slot=${TAG1}"
  echo "hashtag {user}:2 slot=${TAG2}"
} | tee "${VERIFIED_DIR}/c2-slots.txt"

OWNER_PORT="$(python3 - "${SLOT}" "${VERIFIED_DIR}/c1-cluster-nodes.txt" <<'PY'
import sys
slot = int(sys.argv[1])
text = open(sys.argv[2], encoding="utf-8").read().splitlines()
owner = ""
for line in text:
    parts = line.split()
    if len(parts) < 8 or "master" not in parts[2] or "fail" in parts[2]:
        continue
    addr = parts[1].split("@")[0]
    port = addr.rsplit(":", 1)[-1]
    for item in parts[8:]:
        if "-" in item:
            a, b = item.split("-", 1)
            if int(a) <= slot <= int(b):
                owner = port
                break
        elif item.isdigit() and int(item) == slot:
            owner = port
            break
    if owner:
        break
print(owner)
PY
)"
OTHER_PORT=""
for port in 7101 7102 7103 7104 7105 7106; do
  role="$(redis-cli -h 127.0.0.1 -p "${port}" info replication | awk -F: '/^role:/{gsub("\r","",$2); print $2}')"
  if [[ "${role}" == "master" && "${port}" != "${OWNER_PORT}" ]]; then
    OTHER_PORT="${port}"
    break
  fi
done

redis-cli -c -h 127.0.0.1 -p 7101 set "${KEY}" alice >"${VERIFIED_DIR}/c2-set-follow.txt"
redis-cli -c -h 127.0.0.1 -p 7101 get "${KEY}" >"${VERIFIED_DIR}/c2-get-follow.txt"
set +e
MOVED_OUT="$(redis-cli -h 127.0.0.1 -p "${OTHER_PORT}" get "${KEY}" 2>&1)"
set -e
{
  echo "ownerPort=${OWNER_PORT} otherMasterPort=${OTHER_PORT}"
  echo "noRedirect=${MOVED_OUT}"
} | tee "${VERIFIED_DIR}/c2-moved.txt"
GET_FOLLOW="$(tr -d '\r' <"${VERIFIED_DIR}/c2-get-follow.txt")"
if [[ "${GET_FOLLOW}" == "alice" && "${TAG1}" == "${TAG2}" && "${MOVED_OUT}" == *"MOVED"* && -n "${OWNER_PORT}" && -n "${OTHER_PORT}" ]]; then
  pass "槽位可计算，hash tag 同槽，跟随重定向可读写，非 owner 主节点返回 MOVED"
else
  fail "槽位或 MOVED 现象不符合预期 get=${GET_FOLLOW} tag=${TAG1}/${TAG2} moved=${MOVED_OUT}"
fi

log "== C3 主从复制与从节点只读 =="
REPL_MASTER_PORT="${OWNER_PORT}"
redis-cli -h 127.0.0.1 -p "${REPL_MASTER_PORT}" info replication >"${VERIFIED_DIR}/c3-master-replication.txt"
SLAVE_PORT="$(python3 - "${VERIFIED_DIR}/c3-master-replication.txt" <<'PY'
import sys
text = open(sys.argv[1], encoding="utf-8", errors="replace").read().splitlines()
port = ""
for line in text:
    line = line.strip()
    if line.startswith("slave0:"):
        # slave0:ip=127.0.0.1,port=7104,state=online,...
        for item in line.split(":", 1)[1].split(","):
            if item.startswith("port="):
                port = item.split("=", 1)[1]
print(port)
PY
)"
redis-cli -h 127.0.0.1 -p "${SLAVE_PORT}" info replication >"${VERIFIED_DIR}/c3-replica-replication.txt"
set +e
REPLICA_GET_RAW="$(redis-cli -h 127.0.0.1 -p "${SLAVE_PORT}" get "${KEY}" 2>&1)"
set -e
REPLICA_GET_RO="$(printf 'READONLY\nGET %s\n' "${KEY}" | redis-cli -h 127.0.0.1 -p "${SLAVE_PORT}" | tr -d '\r' | tail -n 1)"
{
  echo "masterPort=${REPL_MASTER_PORT} replicaPort=${SLAVE_PORT}"
  echo "replicaGetWithoutReadonly=${REPLICA_GET_RAW}"
  echo "replicaGetAfterReadonly=${REPLICA_GET_RO}"
} | tee "${VERIFIED_DIR}/c3-replica-read.txt"
MASTER_ROLE="$(awk -F: '/^role:/{gsub("\r","",$2); print $2}' "${VERIFIED_DIR}/c3-master-replication.txt")"
REPLICA_ROLE="$(awk -F: '/^role:/{gsub("\r","",$2); print $2}' "${VERIFIED_DIR}/c3-replica-replication.txt")"
LINK="$(awk -F: '/^master_link_status:/{gsub("\r","",$2); print $2}' "${VERIFIED_DIR}/c3-replica-replication.txt")"
if [[ "${MASTER_ROLE}" == "master" && "${REPLICA_ROLE}" == "slave" && "${LINK}" == "up" && "${REPLICA_GET_RO}" == "alice" ]]; then
  pass "主节点 role=master，从节点 role=slave 且 link=up；READONLY 后可读到复制数据"
else
  fail "主从现象不符合预期 master=${MASTER_ROLE} replica=${REPLICA_ROLE} link=${LINK} replicaGet=${REPLICA_GET_RO} raw=${REPLICA_GET_RAW}"
fi

log "== C4 杀掉主节点后的故障转移 =="
{
  echo "beforeKillMasterPort=${REPL_MASTER_PORT} replicaPort=${SLAVE_PORT}"
  redis-cli -h 127.0.0.1 -p 7101 cluster nodes
} >"${VERIFIED_DIR}/c4-before-failover.txt"
redis-cli -h 127.0.0.1 -p "${REPL_MASTER_PORT}" shutdown nosave >/dev/null 2>&1 || true
live_cluster_port() {
  local port
  for port in "${CLUSTER_PORTS[@]}"; do
    if redis-cli -h 127.0.0.1 -p "${port}" ping >/dev/null 2>&1; then
      echo "${port}"
      return 0
    fi
  done
  return 1
}
FAILOVER_OK=0
NEW_ROLE=""
NEW_STATE=""
LIVE_PORT=""
for _ in $(seq 1 40); do
  LIVE_PORT="$(live_cluster_port || true)"
  if [[ -n "${LIVE_PORT}" ]]; then
    NEW_STATE="$(redis-cli -h 127.0.0.1 -p "${LIVE_PORT}" cluster info 2>/dev/null | awk -F: '/cluster_state/{gsub("\r","",$2); print $2}' || true)"
  fi
  if redis-cli -h 127.0.0.1 -p "${SLAVE_PORT}" ping >/dev/null 2>&1; then
    NEW_ROLE="$(redis-cli -h 127.0.0.1 -p "${SLAVE_PORT}" info replication | awk -F: '/^role:/{gsub("\r","",$2); print $2}')"
  fi
  if [[ "${NEW_ROLE}" == "master" && "${NEW_STATE}" == "ok" ]]; then
    FAILOVER_OK=1
    break
  fi
  sleep 0.5
done
{
  echo "after cluster_state=${NEW_STATE} livePort=${LIVE_PORT} replicaPort=${SLAVE_PORT} newRole=${NEW_ROLE}"
  redis-cli -h 127.0.0.1 -p "${SLAVE_PORT}" cluster nodes || true
  echo "getAfterFailover=$(redis-cli -c -h 127.0.0.1 -p "${SLAVE_PORT}" get "${KEY}" || true)"
} | tee "${VERIFIED_DIR}/c4-after-failover.txt"
GET_AFTER="$(redis-cli -c -h 127.0.0.1 -p "${LIVE_PORT}" get "${KEY}" 2>/dev/null | tr -d '\r' || true)"
if [[ "${FAILOVER_OK}" -eq 1 && "${GET_AFTER}" == "alice" ]]; then
  pass "原主退出后从节点提升为 master，原 key 仍可读"
else
  fail "故障转移未完成 newRole=${NEW_ROLE} state=${NEW_STATE} get=${GET_AFTER}"
fi

stop_cluster

log "== T1 Java 客户端超时 =="
"$(cd "$(dirname "$0")" && pwd)/start-standalone.sh" >/dev/null
java -cp "${CLASSES_DIR}" lab.redis.TimeoutDemo ping 127.0.0.1 "${STANDALONE_PORT}" 500 500 \
  | tee "${VERIFIED_DIR}/t1-ping.txt"
set +e
java -cp "${CLASSES_DIR}" lab.redis.TimeoutDemo connect-timeout 192.0.2.1 6379 400 \
  | tee "${VERIFIED_DIR}/t1-connect-timeout.txt"
CONNECT_RC=$?
java -cp "${CLASSES_DIR}" lab.redis.TimeoutDemo read-timeout 127.0.0.1 "${STANDALONE_PORT}" 500 500 0 \
  | tee "${VERIFIED_DIR}/t1-read-timeout.txt"
READ_RC=$?
set -e
PING_OK=0
grep -q 'mode=ping result=ok' "${VERIFIED_DIR}/t1-ping.txt" && PING_OK=1 || true
CONNECT_OK=0
grep -q 'mode=connect-timeout result=timeout' "${VERIFIED_DIR}/t1-connect-timeout.txt" && CONNECT_OK=1 || true
READ_OK=0
grep -q 'mode=read-timeout result=timeout' "${VERIFIED_DIR}/t1-read-timeout.txt" && READ_OK=1 || true
log "pingOk=${PING_OK} connectTimeout=${CONNECT_OK} connectRc=${CONNECT_RC} readTimeout=${READ_OK} readRc=${READ_RC}"
if [[ "${PING_OK}" -eq 1 && "${CONNECT_OK}" -eq 1 && "${READ_OK}" -eq 1 ]]; then
  pass "PING 成功；连接超时和 BLPOP 读超时都能在客户端观察到"
else
  fail "超时对照未全部成立 ping=${PING_OK} connect=${CONNECT_OK} read=${READ_OK}"
fi

log "== B1 无读超时的 BLPOP 拖住业务线程 =="
redis-cli -h 127.0.0.1 -p "${STANDALONE_PORT}" del lab:jobs >/dev/null
SO_TIMEOUT_MS=0 WORKERS=2 "$(cd "$(dirname "$0")" && pwd)/start-app.sh" >/dev/null
PID="$(cat "${RUN_DIR}/app.pid")"
curl -sS "${APP_URL}/api/status" >"${VERIFIED_DIR}/b1-status-before.json"
curl -sS "${APP_URL}/api/block?key=lab:jobs&timeout=0" >"${VERIFIED_DIR}/b1-block-1.json" &
BLOCK1=$!
curl -sS "${APP_URL}/api/block?key=lab:jobs&timeout=0" >"${VERIFIED_DIR}/b1-block-2.json" &
BLOCK2=$!
sleep 0.6
redis-cli -h 127.0.0.1 -p "${STANDALONE_PORT}" info clients >"${VERIFIED_DIR}/b1-redis-clients.txt"
curl -sS --max-time 2 "${APP_URL}/api/status" >"${VERIFIED_DIR}/b1-status-during.json"
set +e
PING_DURING_CODE="$(curl -sS -o "${VERIFIED_DIR}/b1-ping-during.json" -w '%{http_code}' --max-time 2 "${APP_URL}/api/ping")"
PING_DURING_RC=$?
set -e
jstack "${PID}" >"${VERIFIED_DIR}/b1-jstack.txt"
python3 - "${VERIFIED_DIR}/b1-jstack.txt" "${VERIFIED_DIR}/b1-jstack-excerpt.txt" <<'PY'
import sys
src, dest = sys.argv[1], sys.argv[2]
text = open(src, encoding="utf-8", errors="replace").read().splitlines()
blocks, cur = [], []
for line in text:
    if line.startswith('"') and cur:
        blocks.append(cur)
        cur = [line]
    else:
        cur.append(line)
if cur:
    blocks.append(cur)
picked = []
for b in blocks:
    blob = "\n".join(b)
    if "lab.redis.BizApp.block" in blob or "lab.redis.RespClient" in blob:
        picked.append(blob)
open(dest, "w", encoding="utf-8").write("\n\n".join(picked) + ("\n" if picked else ""))
print(len(picked))
PY
BLOCKED_CLIENTS="$(awk -F: '/^blocked_clients:/{gsub("\r","",$2); print $2}' "${VERIFIED_DIR}/b1-redis-clients.txt")"
IN_FLIGHT="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["inFlight"])' "${VERIFIED_DIR}/b1-status-during.json")"
STACK_HIT=0
grep -q "lab.redis.BizApp.block" "${VERIFIED_DIR}/b1-jstack.txt" && STACK_HIT=1 || true
READ_HIT=0
grep -Eq "RespClient|socketRead|NioSocketImpl|Net.poll" "${VERIFIED_DIR}/b1-jstack-excerpt.txt" && READ_HIT=1 || true
log "blocked_clients=${BLOCKED_CLIENTS} inFlight=${IN_FLIGHT} pingDuringHttp=${PING_DURING_CODE} pingRc=${PING_DURING_RC} stackHit=${STACK_HIT} readHit=${READ_HIT}"

redis-cli -h 127.0.0.1 -p "${STANDALONE_PORT}" lpush lab:jobs job-1 >/dev/null
redis-cli -h 127.0.0.1 -p "${STANDALONE_PORT}" lpush lab:jobs job-2 >/dev/null
wait "${BLOCK1}" || true
wait "${BLOCK2}" || true
curl -sS "${APP_URL}/api/ping" >"${VERIFIED_DIR}/b1-ping-after.json"
BLOCK1_REPLY="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("reply",""))' "${VERIFIED_DIR}/b1-block-1.json")"
BLOCK2_REPLY="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("reply",""))' "${VERIFIED_DIR}/b1-block-2.json")"
PING_AFTER="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("reply",""))' "${VERIFIED_DIR}/b1-ping-after.json")"
if [[ "${BLOCKED_CLIENTS}" == "2" && "${IN_FLIGHT}" == "2" && "${PING_DURING_CODE}" == "503" && "${STACK_HIT}" -eq 1 && "${READ_HIT}" -eq 1 && "${PING_AFTER}" == "PONG" ]]; then
  pass "两条 BLPOP 占满 2 个业务名额，/api/ping 返回 503；jstack 停在 BizApp.block / RESP 读；LPUSH 后恢复"
else
  fail "阻塞拖线程现象不完整 blocked=${BLOCKED_CLIENTS} inFlight=${IN_FLIGHT} pingHttp=${PING_DURING_CODE} pingRc=${PING_DURING_RC} stack=${STACK_HIT} read=${READ_HIT} after=${PING_AFTER} replies=${BLOCK1_REPLY}/${BLOCK2_REPLY}"
fi

log "== B2 设置读超时后阻塞调用快速失败，线程可继续服务 =="
stop_app
redis-cli -h 127.0.0.1 -p "${STANDALONE_PORT}" del lab:jobs >/dev/null
SO_TIMEOUT_MS=800 WORKERS=2 "$(cd "$(dirname "$0")" && pwd)/start-app.sh" >/dev/null
set +e
BLOCK_TIMEOUT_CODE="$(curl -sS -o "${VERIFIED_DIR}/b2-block-timeout.json" -w '%{http_code}' --max-time 3 "${APP_URL}/api/block?key=lab:jobs&timeout=0")"
set -e
curl -sS "${APP_URL}/api/ping" >"${VERIFIED_DIR}/b2-ping-after-timeout.json"
{
  echo "blockHttp=${BLOCK_TIMEOUT_CODE}"
  cat "${VERIFIED_DIR}/b2-block-timeout.json"
  echo
  cat "${VERIFIED_DIR}/b2-ping-after-timeout.json"
  echo
} | tee "${VERIFIED_DIR}/b2-timeout-recover.txt"
PING_B2="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("reply",""))' "${VERIFIED_DIR}/b2-ping-after-timeout.json")"
if [[ "${BLOCK_TIMEOUT_CODE}" == "504" ]] && grep -Eqi "timed out|SocketTimeoutException" "${VERIFIED_DIR}/b2-block-timeout.json" && [[ "${PING_B2}" == "PONG" ]]; then
  pass "soTimeout=800ms 时 BLPOP 返回 504，随后 /api/ping 仍可用"
else
  fail "读超时未保护业务线程 http=${BLOCK_TIMEOUT_CODE} ping=${PING_B2}"
fi

log "SUMMARY PASS=${PASS} FAIL=${FAIL}"
echo "PASS=${PASS} FAIL=${FAIL}" | tee "${VERIFIED_DIR}/verify-summary.txt"
[[ "${FAIL}" -eq 0 ]]
