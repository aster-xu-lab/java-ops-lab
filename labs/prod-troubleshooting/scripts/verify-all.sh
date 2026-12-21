#!/usr/bin/env bash
# 按场景顺序复现并落盘证据。失败时仍尽量跑完，最后汇总。
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"
set +e

PASS=0
FAIL=0
REPORT="${VERIFIED_DIR}/verify-report.txt"
: >"${REPORT}"

log() { echo "$*" | tee -a "${REPORT}"; }

pass() {
  PASS=$((PASS + 1))
  log "[PASS] $*"
}

fail() {
  FAIL=$((FAIL + 1))
  log "[FAIL] $*"
}

need_pid() {
  app_pid || { fail "order-app 未运行"; return 1; }
}

restart_lab() {
  HEAP="${1:-384m}" GC_ALGO="${2:-g1}" "${SCRIPT_DIR}/start.sh" >>"${REPORT}" 2>&1
}

log "======== 线上排查实验 verify-all $(date -Iseconds) ========"
log "host=$(hostname) java=$(java -version 2>&1 | head -1) nproc=$(nproc)"

restart_lab 384m
if ! wait_http "${APP_URL}/api/ok" "order-app-a" 5; then
  fail "启动失败，见 ${RUN_DIR}/order-app.log"
  tail -50 "${RUN_DIR}/order-app.log" | tee -a "${REPORT}"
  exit 1
fi

PID="$(app_pid)"
log "instance A pid=${PID}"

# ---------- S10 基线：健康接口 + 日志定界 ----------
log ""
log "----- S10 日志与监控定界（先采基线） -----"
curl -sS -D "${VERIFIED_DIR}/s10-ok-headers.txt" -o "${VERIFIED_DIR}/s10-ok-body.json" \
  "${APP_URL}/api/ok" >/dev/null
curl -sS -o "${VERIFIED_DIR}/s10-fast.json" -w 'fast_http=%{http_code} time=%{time_total}\n' \
  "${APP_URL}/api/scope/fast" | tee -a "${REPORT}"
curl -sS -o "${VERIFIED_DIR}/s10-slow.json" -w 'slow_http=%{http_code} time=%{time_total}\n' \
  "${APP_URL}/api/scope/slow" | tee -a "${REPORT}"
grep 'access method=GET path=/api/scope/' "${RUN_DIR}/order-app.log" | tail -5 \
  | tee "${VERIFIED_DIR}/s10-access-log.txt" | tee -a "${REPORT}"
curl -sS "${MGMT_URL}/actuator/metrics/tomcat.threads.busy" \
  | tee "${VERIFIED_DIR}/s10-tomcat-busy-idle.json" >/dev/null
if grep -q 'path=/api/scope/slow' "${VERIFIED_DIR}/s10-access-log.txt" \
  && grep -q 'path=/api/scope/fast' "${VERIFIED_DIR}/s10-access-log.txt"; then
  pass "S10 访问日志能按 path 区分快/慢接口，且带 trace/instance"
else
  fail "S10 访问日志未同时出现 fast/slow"
fi

# ---------- S01 CPU 高 ----------
log ""
log "----- S01 CPU 高 -----"
"${SCRIPT_DIR}/load.sh" "${APP_URL}/api/fault/cpu?ms=800" 4 10 20 \
  >"${VERIFIED_DIR}/s01-load.txt" 2>&1 &
LOAD_PID=$!
sleep 2
PID="$(app_pid)"
top -H -b -n 2 -d 1 -p "${PID}" >"${VERIFIED_DIR}/s01-top-H.txt" 2>&1
# 取第二次采样里 CPU 最高的线程
HOT_LINE="$(awk 'BEGIN{p=0} /^top -/{p++} p==2 && $1 ~ /^[0-9]+$/ {print}' "${VERIFIED_DIR}/s01-top-H.txt" \
  | sort -k9 -nr | head -1)"
echo "hot_thread: ${HOT_LINE}" | tee -a "${REPORT}"
HOT_NID="$(echo "${HOT_LINE}" | awk '{print $1}')"
jstack_dump "${PID}" "${VERIFIED_DIR}/s01-jstack.txt"
if [[ -n "${HOT_NID}" ]]; then
  HEX="$(printf '%x' "${HOT_NID}")"
  grep -A 18 "nid=0x${HEX} " "${VERIFIED_DIR}/s01-jstack.txt" \
    | tee "${VERIFIED_DIR}/s01-hot-stack.txt" | head -20 | tee -a "${REPORT}"
fi
grep -B 8 -A 4 'FaultController.cpu' "${VERIFIED_DIR}/s01-jstack.txt" | head -24 \
  | tee "${VERIFIED_DIR}/s01-cpu-stack.txt" | tee -a "${REPORT}"
CPU_USAGE="$(metric_value "${MGMT_URL}" "process.cpu.usage" 2>/dev/null || echo n/a)"
echo "during_load process.cpu.usage=${CPU_USAGE}" | tee -a "${REPORT}"
wait "${LOAD_PID}"
cat "${VERIFIED_DIR}/s01-load.txt" | tee -a "${REPORT}"
if grep -q 'FaultController.cpu' "${VERIFIED_DIR}/s01-jstack.txt"; then
  pass "S01 jstack 能看到 FaultController.cpu 热点帧"
else
  fail "S01 未在 jstack 中看到 FaultController.cpu"
fi

# ---------- S02 内存泄漏 ----------
log ""
log "----- S02 内存泄漏（堆持续上涨） -----"
PID="$(app_pid)"
jstat -gcutil "${PID}" >"${VERIFIED_DIR}/s02-jstat-before.txt"
curl -sS "${APP_URL}/api/instance" | tee "${VERIFIED_DIR}/s02-instance-before.json" | tee -a "${REPORT}"
echo
for i in $(seq 1 8); do
  curl -sS "${APP_URL}/api/fault/leak?mb=8" >/dev/null
done
sleep 1
jstat -gcutil "${PID}" 1000 3 | tee "${VERIFIED_DIR}/s02-jstat-after.txt" | tee -a "${REPORT}"
curl -sS "${APP_URL}/api/instance" | tee "${VERIFIED_DIR}/s02-instance-after.json" | tee -a "${REPORT}"
echo
jcmd "${PID}" GC.class_histogram | head -20 | tee "${VERIFIED_DIR}/s02-histo.txt" >/dev/null
HELD="$(python3 -c 'import json; print(json.load(open("'"${VERIFIED_DIR}/s02-instance-after.json"'"))["leakBytes"])')"
echo "leakBytes=${HELD}" | tee -a "${REPORT}"
if [[ "${HELD}" -ge 60000000 ]]; then
  pass "S02 连续 leak 后 heldBytes=${HELD}（约 8×8MB）"
else
  fail "S02 heldBytes 未达到预期: ${HELD}"
fi

# ---------- S02b OOM（独立小堆进程） ----------
log ""
log "----- S02b 小堆 OOM -----"
"${SCRIPT_DIR}/cleanup.sh" >>"${REPORT}" 2>&1
PORT="${INVENTORY_PORT}" DELAY_MS=0 \
  java -jar "${ROOT_DIR}/inventory-mock/target/inventory-mock-1.0.0.jar" \
  >"${RUN_DIR}/inventory.log" 2>&1 &
echo $! >"${RUN_DIR}/inventory.pid"
wait_http "${INVENTORY_URL}/health" "inventory-mock" 20
java -Xms64m -Xmx64m -XX:+HeapDumpOnOutOfMemoryError \
  -XX:HeapDumpPath="${VERIFIED_DIR}/s02b-oom.hprof" \
  -Xlog:gc*:file="${VERIFIED_DIR}/s02b-gc.log":time,uptime,level,tags \
  -jar "${ROOT_DIR}/order-app/target/order-app-1.0.0.jar" \
  >"${RUN_DIR}/oom.log" 2>&1 &
echo $! >"${RUN_DIR}/oom.pid"
if wait_http "${APP_URL}/api/ok" "oom-app" 90; then
  for i in $(seq 1 20); do
    code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 "${APP_URL}/api/fault/leak?mb=8" || echo 000)"
    echo "oom-leak#$i http=${code}" | tee -a "${REPORT}"
    if [[ "${code}" != "200" ]]; then
      break
    fi
    if ! kill -0 "$(cat "${RUN_DIR}/oom.pid")" 2>/dev/null; then
      break
    fi
  done
  sleep 2
  grep -E 'OutOfMemoryError|Java heap space' "${RUN_DIR}/oom.log" \
    | tee "${VERIFIED_DIR}/s02b-oom-log.txt" | tee -a "${REPORT}"
  if grep -q 'OutOfMemoryError' "${RUN_DIR}/oom.log"; then
    pass "S02b 小堆进程出现 OutOfMemoryError"
  else
    fail "S02b 未观察到 OutOfMemoryError，见 ${RUN_DIR}/oom.log"
  fi
  if [[ -f "${VERIFIED_DIR}/s02b-oom.hprof" ]]; then
    ls -lh "${VERIFIED_DIR}/s02b-oom.hprof" | tee -a "${REPORT}"
    # dump 太大不入库，只留体积记录
    echo "heap dump bytes=$(wc -c < "${VERIFIED_DIR}/s02b-oom.hprof")" \
      | tee "${VERIFIED_DIR}/s02b-heapdump-size.txt"
    rm -f "${VERIFIED_DIR}/s02b-oom.hprof"
  else
    log "[info] 未生成 heap dump（进程可能已被杀掉或未触发）"
  fi
else
  fail "S02b 小堆进程未能启动"
  tail -40 "${RUN_DIR}/oom.log" | tee -a "${REPORT}"
fi
kill "$(cat "${RUN_DIR}/oom.pid" 2>/dev/null)" 2>/dev/null || true

# ---------- 重新拉起默认实例 ----------
restart_lab 384m
PID="$(app_pid)"

# ---------- S03 业务线程池打满 ----------
log ""
log "----- S03 业务线程池打满 -----"
"${SCRIPT_DIR}/load.sh" "${APP_URL}/api/pool/biz?workMs=1500" 16 10 20 \
  >"${VERIFIED_DIR}/s03-load.txt" 2>&1 &
LOAD_PID=$!
sleep 2
curl -sS "${APP_URL}/api/pool/stats" | tee "${VERIFIED_DIR}/s03-pool-stats.json" | tee -a "${REPORT}"
echo
jstack_dump "$(app_pid)" "${VERIFIED_DIR}/s03-jstack.txt"
grep -E 'RejectedExecution|biz-pool|ThreadPoolExecutor' "${VERIFIED_DIR}/s03-jstack.txt" | head -20 \
  | tee "${VERIFIED_DIR}/s03-jstack-excerpt.txt" >/dev/null
grep -c 'RejectedExecutionException' "${RUN_DIR}/order-app.log" \
  | tee "${VERIFIED_DIR}/s03-reject-count.txt" >/dev/null
wait "${LOAD_PID}"
cat "${VERIFIED_DIR}/s03-load.txt" | tee -a "${REPORT}"
REJECTS="$(grep -c 'RejectedExecutionException' "${RUN_DIR}/order-app.log" || true)"
echo "RejectedExecutionException count=${REJECTS}" | tee -a "${REPORT}"
BIZ_ACTIVE="$(python3 -c 'import json; print(json.load(open("'"${VERIFIED_DIR}/s03-pool-stats.json"'"))["bizActive"])' 2>/dev/null || echo 0)"
if [[ "${REJECTS}" -ge 1 ]] || [[ "${BIZ_ACTIVE}" == "2" ]]; then
  pass "S03 业务池 active=${BIZ_ACTIVE} reject=${REJECTS}"
else
  fail "S03 未观察到线程池打满或拒绝"
fi

# ---------- S03b Tomcat 工作线程打满（思路对齐 labs/drill-01-thread-pool，本模块独立实现） ----------
log ""
log "----- S03b Tomcat 线程打满（慢下游） -----"
curl -sS "${INVENTORY_URL}/admin/delay?ms=2500" | tee -a "${REPORT}"
echo
"${SCRIPT_DIR}/load.sh" "${APP_URL}/api/order/detail?orderId=LOAD" 20 12 20 \
  >"${VERIFIED_DIR}/s03b-load.txt" 2>&1 &
LOAD_PID=$!
sleep 4
curl -sS "${MGMT_URL}/actuator/metrics/tomcat.threads.busy" \
  | tee "${VERIFIED_DIR}/s03b-tomcat-busy.json" >/dev/null
BUSY="$(metric_value "${MGMT_URL}" "tomcat.threads.busy" 2>/dev/null || echo 0)"
echo "tomcat.threads.busy=${BUSY}" | tee -a "${REPORT}"
jstack_dump "$(app_pid)" "${VERIFIED_DIR}/s03b-jstack.txt"
grep -E 'http-nio-.*-exec-|RestTemplate|NioSocketImpl|Net.poll' "${VERIFIED_DIR}/s03b-jstack.txt" \
  | head -30 | tee "${VERIFIED_DIR}/s03b-jstack-excerpt.txt" >/dev/null
wait "${LOAD_PID}"
cat "${VERIFIED_DIR}/s03b-load.txt" | tee -a "${REPORT}"
curl -sS "${INVENTORY_URL}/admin/delay?ms=0" >/dev/null
# busy 可能是 10.0
BUSY_INT="$(python3 -c "print(int(float('${BUSY}')))" 2>/dev/null || echo 0)"
if [[ "${BUSY_INT}" -ge 8 ]] && grep -q 'RestTemplate' "${VERIFIED_DIR}/s03b-jstack.txt"; then
  pass "S03b Tomcat busy=${BUSY} 且栈含 RestTemplate"
else
  fail "S03b busy=${BUSY} 或栈未命中 RestTemplate"
fi

# ---------- S04 连接池打满 ----------
log ""
log "----- S04 Hikari 连接池打满 -----"
"${SCRIPT_DIR}/load.sh" "${APP_URL}/api/db/hold?ms=2500" 8 10 8 \
  >"${VERIFIED_DIR}/s04-load.txt" 2>&1 &
LOAD_PID=$!
sleep 3
curl -sS "${MGMT_URL}/actuator/metrics/hikaricp.connections.active" \
  | tee "${VERIFIED_DIR}/s04-hikari-active.json" >/dev/null
curl -sS "${MGMT_URL}/actuator/metrics/hikaricp.connections.pending" \
  | tee "${VERIFIED_DIR}/s04-hikari-pending.json" >/dev/null
ACTIVE="$(metric_value "${MGMT_URL}" "hikaricp.connections.active" 2>/dev/null || echo n/a)"
PENDING="$(metric_value "${MGMT_URL}" "hikaricp.connections.pending" 2>/dev/null || echo n/a)"
echo "hikari active=${ACTIVE} pending=${PENDING}" | tee -a "${REPORT}"
jstack_dump "$(app_pid)" "${VERIFIED_DIR}/s04-jstack.txt"
grep -E 'HikariPool|getConnection|PoolBase' "${VERIFIED_DIR}/s04-jstack.txt" | head -20 \
  | tee "${VERIFIED_DIR}/s04-jstack-excerpt.txt" >/dev/null
wait "${LOAD_PID}"
cat "${VERIFIED_DIR}/s04-load.txt" | tee -a "${REPORT}"
grep -E 'HikariPoolTimeout|Connection is not available|HikariPool' "${RUN_DIR}/order-app.log" | tail -8 \
  | tee "${VERIFIED_DIR}/s04-log.txt" | tee -a "${REPORT}"
ACTIVE_INT="$(python3 -c "print(int(float('${ACTIVE}')))" 2>/dev/null || echo 0)"
PENDING_INT="$(python3 -c "print(int(float('${PENDING}')))" 2>/dev/null || echo 0)"
if [[ "${ACTIVE_INT}" -ge 2 ]] || grep -q 'HikariPoolTimeout\|Connection is not available' "${VERIFIED_DIR}/s04-log.txt" "${VERIFIED_DIR}/s04-load.txt"; then
  pass "S04 连接池 active=${ACTIVE} pending=${PENDING}"
else
  fail "S04 未观察到连接池打满"
fi

# ---------- S05 下游超时 ----------
log ""
log "----- S05 下游超时 -----"
curl -sS "${INVENTORY_URL}/admin/delay?ms=2500" >/dev/null
# 默认读超时 8s，单次应变慢但仍 200
curl -sS -o "${VERIFIED_DIR}/s05-slow-ok.json" -w 'long_timeout http=%{http_code} time=%{time_total}\n' \
  --max-time 12 "${APP_URL}/api/order/detail?orderId=S05" | tee -a "${REPORT}"
# 把下游拖到超过读超时：delay 9s > read-timeout 8s
curl -sS "${INVENTORY_URL}/admin/delay?ms=9000" >/dev/null
curl -sS -o "${VERIFIED_DIR}/s05-timeout.json" -w 'timeout http=%{http_code} time=%{time_total}\n' \
  --max-time 12 "${APP_URL}/api/order/detail?orderId=S05T" | tee -a "${REPORT}"
cat "${VERIFIED_DIR}/s05-timeout.json" | tee -a "${REPORT}"
echo
jstack_dump "$(app_pid)" "${VERIFIED_DIR}/s05-jstack-during.txt" || true
grep 'inventory timeout' "${RUN_DIR}/order-app.log" | tail -3 \
  | tee "${VERIFIED_DIR}/s05-log.txt" | tee -a "${REPORT}"
curl -sS "${INVENTORY_URL}/admin/delay?ms=0" >/dev/null
if grep -q 'inventory_timeout' "${VERIFIED_DIR}/s05-timeout.json"; then
  pass "S05 下游超过读超时后返回 inventory_timeout"
else
  fail "S05 未返回 inventory_timeout"
fi

# ---------- S06 慢 SQL ----------
log ""
log "----- S06 慢 SQL / 全表扫描对照 -----"
curl -sS -o "${VERIFIED_DIR}/s06-index.json" -w 'index http=%{http_code} time=%{time_total}\n' \
  "${APP_URL}/api/db/by-order-no?orderNo=ORD-42" | tee -a "${REPORT}"
curl -sS -o "${VERIFIED_DIR}/s06-scan.json" -w 'scan http=%{http_code} time=%{time_total}\n' \
  "${APP_URL}/api/db/scan?note=NEEDLE-ITEM" | tee -a "${REPORT}"
curl -sS -o "${VERIFIED_DIR}/s06-slow.json" -w 'slowsql http=%{http_code} time=%{time_total}\n' \
  "${APP_URL}/api/db/slow?ms=800" | tee -a "${REPORT}"
cat "${VERIFIED_DIR}/s06-index.json" "${VERIFIED_DIR}/s06-scan.json" "${VERIFIED_DIR}/s06-slow.json" \
  | tee -a "${REPORT}"
echo
IDX_MS="$(python3 -c 'import json; print(json.load(open("'"${VERIFIED_DIR}/s06-index.json"'"))["elapsedMs"])')"
SCAN_MS="$(python3 -c 'import json; print(json.load(open("'"${VERIFIED_DIR}/s06-scan.json"'"))["elapsedMs"])')"
SLOW_MS="$(python3 -c 'import json; print(json.load(open("'"${VERIFIED_DIR}/s06-slow.json"'"))["elapsedMs"])')"
echo "indexMs=${IDX_MS} scanMs=${SCAN_MS} slowSqlMs=${SLOW_MS}" | tee -a "${REPORT}"
if [[ "${SLOW_MS}" -ge 700 ]]; then
  pass "S06 可控慢 SQL elapsedMs=${SLOW_MS}；索引 ${IDX_MS}ms vs 扫描 ${SCAN_MS}ms"
else
  fail "S06 慢 SQL 耗时不足: ${SLOW_MS}"
fi

# ---------- S07 死锁 ----------
log ""
log "----- S07 死锁 -----"
curl -sS --max-time 8 "${APP_URL}/api/fault/deadlock?dir=ab" >/dev/null &
curl -sS --max-time 8 "${APP_URL}/api/fault/deadlock?dir=ba" >/dev/null &
# 多打几组提高交错概率
sleep 0.05
for i in 1 2 3 4; do
  curl -sS --max-time 8 "${APP_URL}/api/fault/deadlock?dir=ab" >/dev/null &
  curl -sS --max-time 8 "${APP_URL}/api/fault/deadlock?dir=ba" >/dev/null &
done
sleep 2
jstack -l "$(app_pid)" >"${VERIFIED_DIR}/s07-jstack.txt" 2>&1
grep -A 40 'Found one Java-level deadlock\|Found .* Java-level deadlock' "${VERIFIED_DIR}/s07-jstack.txt" \
  | tee "${VERIFIED_DIR}/s07-deadlock-excerpt.txt" | head -40 | tee -a "${REPORT}"
if grep -q 'Java-level deadlock' "${VERIFIED_DIR}/s07-jstack.txt"; then
  pass "S07 jstack 报告 Java-level deadlock"
else
  fail "S07 未检测到死锁，可能并发交错不够，见 ${VERIFIED_DIR}/s07-jstack.txt"
fi
# 死锁会卡住部分 Tomcat 线程，重启恢复
restart_lab 384m
if ! wait_http "${APP_URL}/api/ok" "order-app-a-after-deadlock" 30; then
  fail "S07 之后重启失败，S08 无法继续"
fi

# ---------- S08 锁竞争 ----------
log ""
log "----- S08 锁竞争（非死锁） -----"
"${SCRIPT_DIR}/load.sh" "${APP_URL}/api/fault/lock?holdMs=200" 12 8 10 \
  >"${VERIFIED_DIR}/s08-load.txt" 2>&1 &
LOAD_PID=$!
sleep 2
jstack -l "$(app_pid)" >"${VERIFIED_DIR}/s08-jstack.txt"
grep -c 'BLOCKED' "${VERIFIED_DIR}/s08-jstack.txt" | tee "${VERIFIED_DIR}/s08-blocked-count.txt" >/dev/null
grep -B 2 -A 12 'BLOCKED' "${VERIFIED_DIR}/s08-jstack.txt" | head -40 \
  | tee "${VERIFIED_DIR}/s08-blocked-excerpt.txt" >/dev/null
grep 'FaultController.lock' "${VERIFIED_DIR}/s08-jstack.txt" | head \
  | tee -a "${REPORT}"
wait "${LOAD_PID}"
cat "${VERIFIED_DIR}/s08-load.txt" | tee -a "${REPORT}"
BLOCKED="$(grep -c 'java.lang.Thread.State: BLOCKED' "${VERIFIED_DIR}/s08-jstack.txt" || true)"
echo "BLOCKED=${BLOCKED}" | tee -a "${REPORT}"
if [[ "${BLOCKED}" -ge 2 ]] && grep -q 'FaultController.lock' "${VERIFIED_DIR}/s08-jstack.txt"; then
  pass "S08 出现 BLOCKED=${BLOCKED} 且栈在 FaultController.lock"
else
  fail "S08 BLOCKED=${BLOCKED}，锁竞争证据不足"
fi

# ---------- S09 GC 抖动：小堆重启 ----------
log ""
log "----- S09 GC 导致接口抖动 -----"
# SerialGC + 小堆：停顿更容易落到旁路接口延迟上。G1 在本机 128m 上 Young Pause 往往只有 1ms 级。
restart_lab 96m serial
python3 - <<'PY' >"${VERIFIED_DIR}/s09-ok-latency.txt"
import time, urllib.request, threading, statistics
ok_lat = []
stop = False

def probe():
    while not stop:
        t0 = time.time()
        try:
            urllib.request.urlopen("http://127.0.0.1:18080/api/ok", timeout=5).read()
            ok_lat.append((time.time() - t0) * 1000)
        except Exception:
            ok_lat.append(-1)

th = threading.Thread(target=probe, daemon=True)
th.start()
time.sleep(2)
base = [x for x in ok_lat if x >= 0]
end = time.time() + 8
while time.time() < end:
    try:
        urllib.request.urlopen("http://127.0.0.1:18080/api/fault/gc?mb=8&times=12", timeout=10).read()
    except Exception:
        pass
time.sleep(0.3)
stop = True
th.join(timeout=2)
press = [x for x in ok_lat[len(base):] if x >= 0]
def summarize(name, arr):
    if not arr:
        print(f"{name} empty")
        return
    arrs = sorted(arr)
    p99 = arrs[min(len(arrs)-1, int(len(arrs)*0.99))]
    print(f"{name} n={len(arr)} avg={statistics.mean(arr):.1f} p99={p99:.1f} max={max(arr):.1f}")
summarize("baseline", base)
summarize("during_gc_churn", press)
print("samples_baseline", ",".join(f"{x:.1f}" for x in base[:20]))
print("samples_press_tail", ",".join(f"{x:.1f}" for x in press[-20:]))
PY
cat "${VERIFIED_DIR}/s09-ok-latency.txt" | tee -a "${REPORT}"
jstat -gcutil "$(app_pid)" 1000 5 | tee "${VERIFIED_DIR}/s09-jstat.txt" | tee -a "${REPORT}"
if [[ -f "${RUN_DIR}/gc-a.log" ]]; then
  grep -E 'Pause Young|Pause Full|Pause' "${RUN_DIR}/gc-a.log" | tail -20 \
    | tee "${VERIFIED_DIR}/s09-gc-excerpt.txt" >/dev/null
  YGC="$(grep -c 'Pause Young\|Pause Full' "${RUN_DIR}/gc-a.log" || true)"
  echo "Pause Young/Full count=${YGC}" | tee -a "${REPORT}"
else
  YGC=0
fi
tail -40 "${RUN_DIR}/gc-a.log" >"${VERIFIED_DIR}/s09-gc-tail.txt" 2>/dev/null || true
BASE_P99="$(awk '/^baseline /{for(i=1;i<=NF;i++) if($i ~ /^p99=/){split($i,a,"="); print a[2]}}' "${VERIFIED_DIR}/s09-ok-latency.txt")"
PRESS_P99="$(awk '/^during_gc_churn /{for(i=1;i<=NF;i++) if($i ~ /^p99=/){split($i,a,"="); print a[2]}}' "${VERIFIED_DIR}/s09-ok-latency.txt")"
PRESS_MAX="$(awk '/^during_gc_churn /{for(i=1;i<=NF;i++) if($i ~ /^max=/){split($i,a,"="); print a[2]}}' "${VERIFIED_DIR}/s09-ok-latency.txt")"
echo "baseline_p99=${BASE_P99} press_p99=${PRESS_P99} press_max=${PRESS_MAX}" | tee -a "${REPORT}"
JITTER_OK="$(python3 - <<PY
base=float("${BASE_P99:-0}" or 0)
press=float("${PRESS_P99:-0}" or 0)
mx=float("${PRESS_MAX:-0}" or 0)
print(1 if (press >= max(base * 2, 15) or mx >= 30) else 0)
PY
)"
if [[ "${YGC}" -ge 3 ]] && [[ "${JITTER_OK}" == "1" ]]; then
  pass "S09 GC Pause=${YGC} 且旁路 p99/max 抬升 press_p99=${PRESS_P99} max=${PRESS_MAX}"
elif [[ "${YGC}" -ge 3 ]]; then
  fail "S09 有 GC 但旁路延迟抬升不明显 press_p99=${PRESS_P99} max=${PRESS_MAX} baseline_p99=${BASE_P99}"
else
  fail "S09 Young GC 次数不足: ${YGC}"
fi

# ---------- S11 单实例 vs 集群 ----------
log ""
log "----- S11 单实例故障 vs 集群 -----"
START_B=1 HEAP=256m "${SCRIPT_DIR}/start.sh" >>"${REPORT}" 2>&1
# start.sh 会 cleanup 再拉起 A+B
if wait_http "${APP_B_URL}/api/ok" "order-app-b" 20; then
  curl -sS -D "${VERIFIED_DIR}/s11-a-headers.txt" -o /dev/null "${APP_URL}/api/ok"
  curl -sS -D "${VERIFIED_DIR}/s11-b-headers.txt" -o /dev/null "${APP_B_URL}/api/ok"
  grep -i 'X-Instance-Id' "${VERIFIED_DIR}/s11-a-headers.txt" "${VERIFIED_DIR}/s11-b-headers.txt" \
    | tee -a "${REPORT}"

  # 共性故障：共享下游变慢，A/B 的详情接口一起变慢
  curl -sS "${INVENTORY_URL}/admin/delay?ms=1200" >/dev/null
  A_DETAIL="$(curl -sS -o /dev/null -w '%{time_total}' --max-time 8 "${APP_URL}/api/order/detail?orderId=S11")"
  B_DETAIL="$(curl -sS -o /dev/null -w '%{time_total}' --max-time 8 "${APP_B_URL}/api/order/detail?orderId=S11")"
  echo "shared_downstream A_detail_s=${A_DETAIL} B_detail_s=${B_DETAIL}" | tee "${VERIFIED_DIR}/s11-shared-downstream.txt" | tee -a "${REPORT}"
  curl -sS "${INVENTORY_URL}/admin/delay?ms=0" >/dev/null

  # 单实例故障：只把 A 的工作线程用锁竞争占住，B 的 /api/ok 应仍快
  "${SCRIPT_DIR}/load.sh" "${APP_URL}/api/fault/lock?holdMs=250" 12 8 10 \
    >"${VERIFIED_DIR}/s11-load-a.txt" 2>&1 &
  LOAD_PID=$!
  sleep 2
  A_CPU_LINE="$(top -b -n 1 -p "$(app_pid)" | awk 'NR>7 {print}')"
  B_CPU_LINE="$(top -b -n 1 -p "$(app_b_pid)" | awk 'NR>7 {print}')"
  echo "A top: ${A_CPU_LINE}" | tee -a "${REPORT}"
  echo "B top: ${B_CPU_LINE}" | tee -a "${REPORT}"
  python3 - <<'PY' | tee "${VERIFIED_DIR}/s11-lb.txt" | tee -a "${REPORT}"
import urllib.request, time
stats = {"a": [], "b": []}
urls = [("a", "http://127.0.0.1:18080/api/ok"), ("b", "http://127.0.0.1:18090/api/ok")]
for i in range(16):
    name, url = urls[i % 2]
    t0 = time.time()
    try:
        urllib.request.urlopen(url, timeout=3).read()
        stats[name].append((time.time() - t0) * 1000)
    except Exception:
        stats[name].append(3000)
    time.sleep(0.05)
for name, arr in stats.items():
    avg = sum(arr)/len(arr)
    print(f"lb instance {name} n={len(arr)} avgMs={avg:.1f} maxMs={max(arr):.1f}")
PY
  wait "${LOAD_PID}"
  A_AVG="$(awk '/instance a /{for(i=1;i<=NF;i++) if($i ~ /^avgMs=/){split($i,a,"="); print a[2]}}' "${VERIFIED_DIR}/s11-lb.txt")"
  B_AVG="$(awk '/instance b /{for(i=1;i<=NF;i++) if($i ~ /^avgMs=/){split($i,a,"="); print a[2]}}' "${VERIFIED_DIR}/s11-lb.txt")"
  A_OK="$(curl -sS "${APP_URL}/api/instance")"
  B_OK="$(curl -sS "${APP_B_URL}/api/instance")"
  echo "A ${A_OK}" | tee "${VERIFIED_DIR}/s11-instance-a.json" | tee -a "${REPORT}"
  echo "B ${B_OK}" | tee "${VERIFIED_DIR}/s11-instance-b.json" | tee -a "${REPORT}"
  SHARED_OK="$(python3 - <<PY
a=float("${A_DETAIL}")
b=float("${B_DETAIL}")
print(1 if a>=1.0 and b>=1.0 else 0)
PY
)"
  LOCAL_OK="$(python3 - <<PY
a=float("${A_AVG:-0}")
b=float("${B_AVG:-0}")
print(1 if a > b * 3 and a > 50 else 0)
PY
)"
  if echo "${A_OK}" | grep -q '"instanceId":"a"' && echo "${B_OK}" | grep -q '"instanceId":"b"' \
    && [[ "${SHARED_OK}" == "1" ]] && [[ "${LOCAL_OK}" == "1" ]]; then
    pass "S11 共享下游时 A/B 一起慢；只打 A 时 A avgMs=${A_AVG} B avgMs=${B_AVG}"
  else
    fail "S11 shared=${SHARED_OK} local=${LOCAL_OK} A=${A_AVG} B=${B_AVG} detailA=${A_DETAIL} detailB=${B_DETAIL}"
  fi
else
  fail "S11 实例 B 未启动"
fi

# ---------- S12 止血与根治 ----------
log ""
log "----- S12 止血（缩短超时）与根治（下游恢复） -----"
# 确保 A 在跑
if ! curl -fsS --max-time 2 "${APP_URL}/api/ok" >/dev/null; then
  restart_lab 384m
fi
curl -sS "${INVENTORY_URL}/admin/delay?ms=2500" >/dev/null
# 止血前：长超时，请求被拖 ~2.5s
curl -sS -o "${VERIFIED_DIR}/s12-before.json" -w 'before http=%{http_code} time=%{time_total}\n' \
  --max-time 12 "${APP_URL}/api/order/detail?orderId=S12" | tee -a "${REPORT}"
# 止血：fastFail 400ms 超时，快速失败
curl -sS -o "${VERIFIED_DIR}/s12-fastfail.json" -w 'fastFail http=%{http_code} time=%{time_total}\n' \
  --max-time 5 "${APP_URL}/api/order/detail?orderId=S12&fastFail=true" | tee -a "${REPORT}"
# 根治：下游恢复
curl -sS "${INVENTORY_URL}/admin/delay?ms=0" >/dev/null
curl -sS -o "${VERIFIED_DIR}/s12-after.json" -w 'after_fix http=%{http_code} time=%{time_total}\n' \
  --max-time 5 "${APP_URL}/api/order/detail?orderId=S12" | tee -a "${REPORT}"
BEFORE_T="$(python3 -c 'import json; print(json.load(open("'"${VERIFIED_DIR}/s12-before.json"'")).get("elapsedMs",-1))')"
FAST_ERR="$(python3 -c 'import json; print(json.load(open("'"${VERIFIED_DIR}/s12-fastfail.json"'")).get("error",""))')"
AFTER_T="$(python3 -c 'import json; print(json.load(open("'"${VERIFIED_DIR}/s12-after.json"'")).get("elapsedMs",-1))')"
echo "beforeElapsedMs=${BEFORE_T} fastFailError=${FAST_ERR} afterElapsedMs=${AFTER_T}" | tee -a "${REPORT}"
if [[ "${BEFORE_T}" -ge 2000 ]] && [[ "${FAST_ERR}" == "inventory_timeout" ]] && [[ "${AFTER_T}" -ge 0 ]] && [[ "${AFTER_T}" -lt 1000 ]]; then
  pass "S12 止血快速失败 + 根治后延迟回落"
else
  fail "S12 before=${BEFORE_T} fast=${FAST_ERR} after=${AFTER_T}"
fi

log ""
log "======== 汇总 PASS=${PASS} FAIL=${FAIL} ========"
echo "PASS=${PASS} FAIL=${FAIL}" | tee "${VERIFIED_DIR}/verify-summary.txt"
# 保持进程给后续人工复查，不自动 cleanup
if [[ "${FAIL}" -ne 0 ]]; then
  exit 1
fi
exit 0
