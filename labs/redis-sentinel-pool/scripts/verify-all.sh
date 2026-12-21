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
  stop_standalone || true
  stop_sentinel_group || true
  stop_migrate_cluster || true
  stop_partition_cluster || true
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
mvn -version | head -n 1 | tee -a "${REPORT}"
log "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"

log "== S1 Sentinel 主从与互相发现 =="
"$(cd "$(dirname "$0")" && pwd)/start-sentinel.sh" | tee "${VERIFIED_DIR}/s1-start.txt"
redis-cli -h 127.0.0.1 -p "${MASTER_PORT}" set "${SENTINEL_KEY}" before-failover >/dev/null
MASTER_ROLE="$(redis-cli -h 127.0.0.1 -p "${MASTER_PORT}" info replication | awk -F: '/^role:/{gsub("\r","",$2); print $2}')"
REPLICA_ROLE="$(redis-cli -h 127.0.0.1 -p "${REPLICA_PORT}" info replication | awk -F: '/^role:/{gsub("\r","",$2); print $2}')"
LINK="$(redis-cli -h 127.0.0.1 -p "${REPLICA_PORT}" info replication | awk -F: '/^master_link_status:/{gsub("\r","",$2); print $2}')"
REPLICA_GET="$(redis-cli -h 127.0.0.1 -p "${REPLICA_PORT}" get "${SENTINEL_KEY}" | tr -d '\r')"
{
  echo "masterRole=${MASTER_ROLE} replicaRole=${REPLICA_ROLE} link=${LINK} replicaGet=${REPLICA_GET}"
  echo "--- master replication ---"
  redis-cli -h 127.0.0.1 -p "${MASTER_PORT}" info replication
  echo "--- replica replication ---"
  redis-cli -h 127.0.0.1 -p "${REPLICA_PORT}" info replication
  echo "--- sentinel master ---"
  redis-cli -h 127.0.0.1 -p 27201 sentinel master "${MASTER_NAME}"
  echo "--- sentinel replicas ---"
  redis-cli -h 127.0.0.1 -p 27201 sentinel replicas "${MASTER_NAME}"
  echo "--- sentinel sentinels ---"
  redis-cli -h 127.0.0.1 -p 27201 sentinel sentinels "${MASTER_NAME}"
  echo "get-master=$(redis-cli -h 127.0.0.1 -p 27201 sentinel get-master-addr-by-name "${MASTER_NAME}" | tr '\n' ' ')"
} | tee "${VERIFIED_DIR}/s1-topology.txt"
OTHERS="$(sentinel_field 27201 num-other-sentinels)"
QUORUM="$(sentinel_field 27201 quorum)"
MASTER_ADDR="$(redis-cli -h 127.0.0.1 -p 27201 sentinel get-master-addr-by-name "${MASTER_NAME}" | tr '\n' ' ')"
if [[ "${MASTER_ROLE}" == "master" && "${REPLICA_ROLE}" == "slave" && "${LINK}" == "up" && "${REPLICA_GET}" == "before-failover" && "${OTHERS}" == "2" && "${QUORUM}" == "2" && "${MASTER_ADDR}" == *"7201"* ]]; then
  pass "主从复制正常，3 个 Sentinel 互相发现，quorum=2，从节点可读到主节点写入的值"
else
  fail "Sentinel 拓扑不符合预期 master=${MASTER_ROLE} replica=${REPLICA_ROLE} link=${LINK} get=${REPLICA_GET} others=${OTHERS} quorum=${QUORUM} addr=${MASTER_ADDR}"
fi

log "== S2 主节点退出后的 Sentinel 故障转移 =="
{
  echo "before masterPort=${MASTER_PORT} replicaPort=${REPLICA_PORT}"
  redis-cli -h 127.0.0.1 -p 27201 sentinel master "${MASTER_NAME}"
} >"${VERIFIED_DIR}/s2-before-failover.txt"
redis-cli -h 127.0.0.1 -p "${MASTER_PORT}" shutdown nosave >/dev/null 2>&1 || true
FAILOVER_OK=0
NEW_ROLE=""
NEW_PORT=""
FLAGS=""
: >"${VERIFIED_DIR}/s2-failover-timeline.txt"
for i in $(seq 1 40); do
  FLAGS="$(sentinel_field 27201 flags || true)"
  NEW_PORT="$(sentinel_field 27201 port || true)"
  if timeout 1 redis-cli -h 127.0.0.1 -p "${REPLICA_PORT}" ping >/dev/null 2>&1; then
    NEW_ROLE="$(redis-cli -h 127.0.0.1 -p "${REPLICA_PORT}" info replication | awk -F: '/^role:/{gsub("\r","",$2); print $2}')"
  fi
  echo "t=${i} flags=${FLAGS} sentinelMasterPort=${NEW_PORT} replicaRole=${NEW_ROLE}" | tee -a "${VERIFIED_DIR}/s2-failover-timeline.txt"
  if [[ "${NEW_ROLE}" == "master" && "${NEW_PORT}" == "${REPLICA_PORT}" && "${FLAGS}" != *"disconnected"* && "${FLAGS}" != *"s_down"* ]]; then
    FAILOVER_OK=1
    break
  fi
  sleep 0.4
done
GET_AFTER="$(redis-cli -h 127.0.0.1 -p "${REPLICA_PORT}" get "${SENTINEL_KEY}" | tr -d '\r' || true)"
{
  echo "failoverOk=${FAILOVER_OK} newRole=${NEW_ROLE} sentinelMasterPort=${NEW_PORT} flags=${FLAGS} getAfter=${GET_AFTER}"
  redis-cli -h 127.0.0.1 -p "${REPLICA_PORT}" info replication
  redis-cli -h 127.0.0.1 -p 27201 sentinel get-master-addr-by-name "${MASTER_NAME}"
  echo "--- sentinel log ---"
  cat "${RUN_DIR}/sentinel/27201/sentinel.log"
} | tee "${VERIFIED_DIR}/s2-after-failover.txt"
SAW_SDOWN=0
grep -q 's_down' "${VERIFIED_DIR}/s2-failover-timeline.txt" && SAW_SDOWN=1 || true
SAW_ODOWN=0
grep -q 'o_down' "${VERIFIED_DIR}/s2-failover-timeline.txt" && SAW_ODOWN=1 || true
if [[ "${FAILOVER_OK}" -eq 1 && "${GET_AFTER}" == "before-failover" ]]; then
  pass "原主退出后出现下线标记，原从提升为 master，Sentinel 指向新主，原 key 仍可读 sdown=${SAW_SDOWN} odown=${SAW_ODOWN}"
else
  fail "Sentinel 故障转移未完成 role=${NEW_ROLE} port=${NEW_PORT} flags=${FLAGS} get=${GET_AFTER}"
fi

log "== S3 旧主重新加入后变为新主的从节点 =="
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
REJOIN_OK=0
OLD_ROLE=""
OLD_LINK=""
OLD_MASTER_PORT=""
for _ in $(seq 1 80); do
  OLD_ROLE="$(redis-cli -h 127.0.0.1 -p "${MASTER_PORT}" info replication | awk -F: '/^role:/{gsub("\r","",$2); print $2}')"
  OLD_LINK="$(redis-cli -h 127.0.0.1 -p "${MASTER_PORT}" info replication | awk -F: '/^master_link_status:/{gsub("\r","",$2); print $2}')"
  OLD_MASTER_PORT="$(redis-cli -h 127.0.0.1 -p "${MASTER_PORT}" info replication | awk -F: '/^master_port:/{gsub("\r","",$2); print $2}')"
  if [[ "${OLD_ROLE}" == "slave" && "${OLD_LINK}" == "up" && "${OLD_MASTER_PORT}" == "${REPLICA_PORT}" ]]; then
    REJOIN_OK=1
    break
  fi
  sleep 0.25
done
{
  echo "rejoinOk=${REJOIN_OK} oldMasterRole=${OLD_ROLE} link=${OLD_LINK} masterPort=${OLD_MASTER_PORT}"
  redis-cli -h 127.0.0.1 -p "${MASTER_PORT}" info replication
} | tee "${VERIFIED_DIR}/s3-old-master-rejoin.txt"
if [[ "${REJOIN_OK}" -eq 1 ]]; then
  pass "旧主重新拉起后被 Sentinel 改成新主的从节点"
else
  fail "旧主未变成新主的从节点 role=${OLD_ROLE} link=${OLD_LINK} masterPort=${OLD_MASTER_PORT}"
fi

log "== S4 JedisSentinelPool 在故障转移后仍能发现主节点 =="
java -cp "${LAB_CP}" lab.redis.SentinelPoolDemo ping-get "${MASTER_NAME}" "${SENTINEL_KEY}" \
  127.0.0.1:27201 127.0.0.1:27202 127.0.0.1:27203 \
  | tee "${VERIFIED_DIR}/s4-jedis-sentinel-pool.txt"
if grep -q 'mode=sentinel-pool result=ok' "${VERIFIED_DIR}/s4-jedis-sentinel-pool.txt" \
  && grep -q "value=before-failover" "${VERIFIED_DIR}/s4-jedis-sentinel-pool.txt" \
  && grep -q "currentMaster=.*:${REPLICA_PORT}" "${VERIFIED_DIR}/s4-jedis-sentinel-pool.txt"; then
  pass "JedisSentinelPool 在故障转移后连到新主并读到原值"
else
  fail "JedisSentinelPool 未在故障转移后读到新主"
fi

stop_sentinel_group

log "== P1 Jedis 连接池 PING =="
"$(cd "$(dirname "$0")" && pwd)/start-standalone.sh" >/dev/null
java -cp "${LAB_CP}" lab.redis.PoolTimeoutDemo ping 127.0.0.1 "${STANDALONE_PORT}" \
  | tee "${VERIFIED_DIR}/p1-ping.txt"
if grep -q 'mode=ping result=ok' "${VERIFIED_DIR}/p1-ping.txt" && grep -q 'reply=PONG' "${VERIFIED_DIR}/p1-ping.txt"; then
  pass "JedisPool PING 成功"
else
  fail "JedisPool PING 失败"
fi

log "== P2 连接池耗尽后的等待超时 =="
java -cp "${LAB_CP}" lab.redis.PoolTimeoutDemo pool-wait 127.0.0.1 "${STANDALONE_PORT}" 2 400 \
  | tee "${VERIFIED_DIR}/p2-pool-wait.txt"
if grep -q 'mode=pool-wait result=timeout' "${VERIFIED_DIR}/p2-pool-wait.txt" \
  && grep -q 'Could not get a resource from the pool' "${VERIFIED_DIR}/p2-pool-wait.txt" \
  && grep -q 'afterReturn ping=PONG' "${VERIFIED_DIR}/p2-pool-wait.txt"; then
  pass "maxTotal=2 时第三条借连接在 maxWait 后失败，归还后 PING 恢复"
else
  fail "连接池等待超时现象不符合预期"
fi

log "== P3 连接超时 =="
set +e
java -cp "${LAB_CP}" lab.redis.PoolTimeoutDemo connect-timeout 192.0.2.1 6379 400 \
  | tee "${VERIFIED_DIR}/p3-connect-timeout.txt"
set -e
if grep -q 'mode=connect-timeout result=timeout' "${VERIFIED_DIR}/p3-connect-timeout.txt"; then
  pass "连文档网段时 Jedis 连接超时"
else
  fail "连接超时未观察到"
fi

log "== P4 CLIENT PAUSE 触发 socket 读超时 =="
redis-cli -h 127.0.0.1 -p "${STANDALONE_PORT}" set lab:pause paused-value >/dev/null
java -cp "${LAB_CP}" lab.redis.PoolTimeoutDemo read-timeout 127.0.0.1 "${STANDALONE_PORT}" 400 2500 \
  | tee "${VERIFIED_DIR}/p4-read-timeout.txt"
sleep 2.6
AFTER_PAUSE="$(redis-cli -h 127.0.0.1 -p "${STANDALONE_PORT}" get lab:pause | tr -d '\r')"
echo "afterPauseGet=${AFTER_PAUSE}" | tee -a "${VERIFIED_DIR}/p4-read-timeout.txt"
if grep -q 'mode=read-timeout result=timeout' "${VERIFIED_DIR}/p4-read-timeout.txt" \
  && grep -Eq 'Read timed out|SocketTimeoutException' "${VERIFIED_DIR}/p4-read-timeout.txt" \
  && [[ "${AFTER_PAUSE}" == "paused-value" ]]; then
  pass "CLIENT PAUSE 期间 GET 触发 socket 读超时，暂停结束后 Redis 仍可读"
else
  fail "读超时对照未成立 afterPauseGet=${AFTER_PAUSE}"
fi

log "== P5 BLPOP 需要 blockingSocketTimeoutMillis =="
java -cp "${LAB_CP}" lab.redis.PoolTimeoutDemo blpop-block-timeout 127.0.0.1 "${STANDALONE_PORT}" 400 \
  | tee "${VERIFIED_DIR}/p5-blpop-block-timeout.txt"
set +e
timeout 2 java -cp "${LAB_CP}" lab.redis.PoolTimeoutDemo blpop-so-only 127.0.0.1 "${STANDALONE_PORT}" 400 \
  >"${VERIFIED_DIR}/p5-blpop-so-only.txt" 2>&1
SO_ONLY_RC=$?
set -e
{
  echo "soOnlyRc=${SO_ONLY_RC}"
  cat "${VERIFIED_DIR}/p5-blpop-so-only.txt"
} | tee "${VERIFIED_DIR}/p5-blpop-so-only-wrap.txt"
if grep -q 'mode=blpop-block-timeout result=timeout' "${VERIFIED_DIR}/p5-blpop-block-timeout.txt" \
  && grep -Eq 'Read timed out|SocketTimeoutException' "${VERIFIED_DIR}/p5-blpop-block-timeout.txt" \
  && [[ "${SO_ONLY_RC}" -eq 124 ]]; then
  pass "BLPOP 在 blockingSocketTimeoutMillis 下超时；只设 socketTimeoutMillis 时 2 秒内未返回"
else
  fail "BLPOP 超时对照未成立 soOnlyRc=${SO_ONLY_RC}"
fi

stop_standalone

log "== M1 槽迁移中的 ASK 与完成后的 MOVED =="
"$(cd "$(dirname "$0")" && pwd)/start-migrate-cluster.sh" | tee "${VERIFIED_DIR}/m1-cluster-create.txt"
python3 - "${VERIFIED_DIR}" <<'PY'
import subprocess, sys, time
out_dir = sys.argv[1]

def cli(port, *args, host="127.0.0.1"):
    cmd = ["redis-cli", "-h", host, "-p", str(port), *args]
    return subprocess.check_output(cmd, text=True).replace("\r", "")

def owner_of(slot):
    nodes = cli(7301, "cluster", "nodes").splitlines()
    for line in nodes:
        parts = line.split()
        if len(parts) < 8 or "master" not in parts[2] or "fail" in parts[2]:
            continue
        port = parts[1].split("@")[0].rsplit(":", 1)[-1]
        for item in parts[8:]:
            if "-" in item:
                a, b = item.split("-", 1)
                if int(a) <= slot <= int(b):
                    return int(port)
            elif item.isdigit() and int(item) == slot:
                return int(port)
    raise SystemExit(f"no owner for slot {slot}")

key = None
slot = None
src = None
for i in range(1, 400):
    cand = f"mig:{i}"
    cand_slot = int(cli(7301, "cluster", "keyslot", cand).strip())
    cand_owner = owner_of(cand_slot)
    if cand_owner == 7301:
        key, slot, src = cand, cand_slot, cand_owner
        break
if key is None:
    raise SystemExit("no key owned by 7301")
dest = 7302 if owner_of(slot) != 7302 else 7303
subprocess.check_call(["redis-cli", "-c", "-h", "127.0.0.1", "-p", "7301", "set", key, "migrated-value"])
src_id = cli(src, "cluster", "myid").strip()
dst_id = cli(dest, "cluster", "myid").strip()
cli(dest, "cluster", "setslot", str(slot), "importing", src_id)
cli(src, "cluster", "setslot", str(slot), "migrating", dst_id)
during_src = subprocess.run(["redis-cli", "-h", "127.0.0.1", "-p", str(src), "get", key], text=True, capture_output=True)
during_dst = subprocess.run(["redis-cli", "-h", "127.0.0.1", "-p", str(dest), "get", key], text=True, capture_output=True)
cli(src, "migrate", "127.0.0.1", str(dest), key, "0", "5000")
after_src = subprocess.run(["redis-cli", "-h", "127.0.0.1", "-p", str(src), "get", key], text=True, capture_output=True)
after_dst = subprocess.run(["redis-cli", "-h", "127.0.0.1", "-p", str(dest), "get", key], text=True, capture_output=True)
asking = subprocess.run(
    ["redis-cli", "-h", "127.0.0.1", "-p", str(dest)],
    input=f"ASKING\nGET {key}\n",
    text=True,
    capture_output=True,
)
for port in (7301, 7302, 7303, 7304, 7305, 7306):
    cli(port, "cluster", "setslot", str(slot), "node", dst_id)
time.sleep(0.3)
moved = subprocess.run(["redis-cli", "-h", "127.0.0.1", "-p", str(src), "get", key], text=True, capture_output=True)
follow = subprocess.check_output(["redis-cli", "-c", "-h", "127.0.0.1", "-p", "7301", "get", key], text=True).replace("\r", "").strip()
report = "\n".join([
    f"key={key} slot={slot} src={src} dest={dest}",
    f"srcId={src_id} dstId={dst_id}",
    f"duringSourceGet={during_src.stdout.strip()} err={during_src.stderr.strip()}",
    f"duringDestGet={during_dst.stdout.strip()} err={during_dst.stderr.strip()}",
    f"afterMigrateSourceGet={after_src.stdout.strip()} err={after_src.stderr.strip()}",
    f"afterMigrateDestGet={after_dst.stdout.strip()} err={after_dst.stderr.strip()}",
    f"askingDest={asking.stdout.strip()} err={asking.stderr.strip()}",
    f"afterNodeSourceGet={moved.stdout.strip()} err={moved.stderr.strip()}",
    f"followGet={follow}",
])
open(f"{out_dir}/m1-slot-migrate.txt", "w", encoding="utf-8").write(report + "\n")
print(report)
ask_ok = "ASK" in (after_src.stdout + after_src.stderr)
moved_ok = "MOVED" in (moved.stdout + moved.stderr)
open(f"{out_dir}/m1-slot-migrate-check.txt", "w", encoding="utf-8").write(
    f"askOk={int(ask_ok)} movedOk={int(moved_ok)} followGet={follow} duringSource={during_src.stdout.strip()}\n"
)
PY
cat "${VERIFIED_DIR}/m1-slot-migrate.txt" | tee -a "${REPORT}" >/dev/null
ASK_OK="$(awk -F= '/askOk=/{print $2}' "${VERIFIED_DIR}/m1-slot-migrate-check.txt" | awk '{print $1}')"
MOVED_OK="$(awk '{for(i=1;i<=NF;i++) if($i ~ /^movedOk=/){split($i,a,"="); print a[2]}}' "${VERIFIED_DIR}/m1-slot-migrate-check.txt")"
FOLLOW_GET="$(awk '{for(i=1;i<=NF;i++) if($i ~ /^followGet=/){split($i,a,"="); print a[2]}}' "${VERIFIED_DIR}/m1-slot-migrate-check.txt")"
DURING_SRC="$(awk '{for(i=1;i<=NF;i++) if($i ~ /^duringSource=/){split($i,a,"="); print a[2]}}' "${VERIFIED_DIR}/m1-slot-migrate-check.txt")"
if [[ "${ASK_OK}" == "1" && "${MOVED_OK}" == "1" && "${FOLLOW_GET}" == "migrated-value" && "${DURING_SRC}" == "migrated-value" ]]; then
  pass "槽迁移中源节点对已迁走的 key 返回 ASK，完成后旧 owner 返回 MOVED，跟随重定向仍可读"
else
  fail "槽迁移现象不符合预期 ask=${ASK_OK} moved=${MOVED_OK} follow=${FOLLOW_GET} during=${DURING_SRC}"
fi

stop_migrate_cluster

log "== N1 本机双回环地址分区下的客户端可达性 =="
if sudo -n true 2>/dev/null && command -v iptables >/dev/null; then
  "$(cd "$(dirname "$0")" && pwd)/start-partition-cluster.sh" | tee "${VERIFIED_DIR}/n1-cluster-create.txt"
  redis-cli -c -h 127.0.0.1 -p 7401 set part:maj maj-ok >/dev/null
  MINKEY="$(python3 - <<'PY'
import subprocess
for i in range(1, 500):
    k = f"iso:{i}"
    slot = int(subprocess.check_output(["redis-cli", "-h", "127.0.0.1", "-p", "7401", "cluster", "keyslot", k], text=True))
    if slot >= 10923:
        print(k)
        break
PY
)"
  redis-cli -c -h 127.0.0.1 -p 7401 set "${MINKEY}" min-ok >/dev/null
  BEFORE_MIN="$(redis-cli -c -h 127.0.0.1 -p 7401 get "${MINKEY}" | tr -d '\r')"
  redis-cli -h 127.0.0.1 -p 7401 cluster info >"${VERIFIED_DIR}/n1-before-info.txt"
  redis-cli -h 127.0.0.1 -p 7401 cluster nodes >"${VERIFIED_DIR}/n1-before-nodes.txt"
  sudo iptables -I INPUT -s 127.0.0.1 -d 127.0.0.2 -j DROP
  sudo iptables -I INPUT -s 127.0.0.2 -d 127.0.0.1 -j DROP
  sudo iptables -I OUTPUT -s 127.0.0.1 -d 127.0.0.2 -j DROP
  sudo iptables -I OUTPUT -s 127.0.0.2 -d 127.0.0.1 -j DROP
  sleep 3
  redis-cli -h 127.0.0.1 -p 7401 cluster info >"${VERIFIED_DIR}/n1-during-maj-info.txt"
  redis-cli -h 127.0.0.1 -p 7401 cluster nodes >"${VERIFIED_DIR}/n1-during-maj-nodes.txt"
  python3 - "${VERIFIED_DIR}/n1-during-min-info.txt" <<'PY'
import socket, sys
s = socket.socket()
s.settimeout(2)
s.bind(("127.0.0.2", 0))
s.connect(("127.0.0.2", 7403))
s.sendall(b"CLUSTER INFO\r\n")
data = b""
while True:
    chunk = s.recv(4096)
    if not chunk:
        break
    data += chunk
    if b"cluster_stats_messages_received" in data:
        break
text = data.decode("utf-8", "replace")
# RESP bulk string: $<len>\r\n<body>
if "\r\n" in text:
    body = text.split("\r\n", 1)[1]
else:
    body = text
open(sys.argv[1], "w", encoding="utf-8").write(body)
print(body)
PY
  set +e
  MAJ_GET="$(timeout 2 redis-cli -c -h 127.0.0.1 -p 7401 get part:maj | tr -d '\r')"
  MAJ_RC=$?
  timeout 2 redis-cli -c -h 127.0.0.1 -p 7401 get "${MINKEY}" >"${VERIFIED_DIR}/n1-min-get.txt" 2>&1
  MIN_RC=$?
  set -e
  sudo iptables -L OUTPUT -v -n >"${VERIFIED_DIR}/n1-iptables-output.txt"
  DROP_PKTS="$(awk '/127.0.0.1/ && /127.0.0.2/ {print $1; exit}' "${VERIFIED_DIR}/n1-iptables-output.txt")"
  MAJ_STATE="$(awk -F: '/cluster_state/{gsub("\r","",$2); print $2}' "${VERIFIED_DIR}/n1-during-maj-info.txt")"
  MIN_STATE="$(awk -F: '/cluster_state/{gsub("\r","",$2); print $2}' "${VERIFIED_DIR}/n1-during-min-info.txt")"
  {
    echo "minKey=${MINKEY} beforeMin=${BEFORE_MIN}"
    echo "majGet=${MAJ_GET} majRc=${MAJ_RC} minRc=${MIN_RC}"
    echo "majState=${MAJ_STATE} minState=${MIN_STATE} dropPkts=${DROP_PKTS}"
    echo "--- min get ---"
    cat "${VERIFIED_DIR}/n1-min-get.txt"
  } | tee "${VERIFIED_DIR}/n1-partition-summary.txt"
  clear_partition_rules
  if [[ "${BEFORE_MIN}" == "min-ok" && "${MAJ_GET}" == "maj-ok" && "${MIN_RC}" -ne 0 && "${DROP_PKTS}" =~ ^[1-9][0-9]*$ ]]; then
    pass "本机分区后多数派本地 key 仍可读，少数派 key 从多数派访问超时，iptables 计数增加 majState=${MAJ_STATE} minState=${MIN_STATE}"
  else
    fail "本机分区现象不符合预期 beforeMin=${BEFORE_MIN} majGet=${MAJ_GET} minRc=${MIN_RC} drop=${DROP_PKTS}"
  fi
  stop_partition_cluster
else
  log "SKIP: 无免密 sudo 或 iptables，未做本机分区"
  echo "skipped" >"${VERIFIED_DIR}/n1-partition-summary.txt"
fi

log "SUMMARY PASS=${PASS} FAIL=${FAIL}"
echo "PASS=${PASS} FAIL=${FAIL}" | tee "${VERIFIED_DIR}/verify-summary.txt"
[[ "${FAIL}" -eq 0 ]]
