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

json_num() {
  python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$1" "$2"
}

trap stop_app EXIT
compile_lab
stop_app
"$(cd "$(dirname "$0")" && pwd)/start.sh" >/dev/null

log "== 环境 =="
java -version 2>&1 | tee -a "${REPORT}"
log "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
PID="$(cat "${RUN_DIR}/app.pid")"

log "== L1 正常借还必须归还 =="
curl -sS "${APP_URL}/api/ok" >"${VERIFIED_DIR}/l1-ok.json"
curl -sS "${APP_URL}/api/pool" >"${VERIFIED_DIR}/l1-pool-after-ok.json"
ACTIVE="$(json_num "${VERIFIED_DIR}/l1-pool-after-ok.json" active)"
IDLE="$(json_num "${VERIFIED_DIR}/l1-pool-after-ok.json" idle)"
if grep -q '"path":"ok"' "${VERIFIED_DIR}/l1-ok.json" && [[ "${ACTIVE}" == "0" && "${IDLE}" == "3" ]]; then
  pass "正常请求后 active=0 idle=3"
else
  fail "正常借还后池状态异常 active=${ACTIVE} idle=${IDLE}"
fi

log "== L2 泄漏三次后池耗尽 =="
curl -sS "${APP_URL}/api/leak" >"${VERIFIED_DIR}/l2-leak-1.json"
curl -sS "${APP_URL}/api/leak" >"${VERIFIED_DIR}/l2-leak-2.json"
curl -sS "${APP_URL}/api/leak" >"${VERIFIED_DIR}/l2-leak-3.json"
curl -sS "${APP_URL}/api/pool" >"${VERIFIED_DIR}/l2-pool-exhausted.json"
ACTIVE="$(json_num "${VERIFIED_DIR}/l2-pool-exhausted.json" active)"
IDLE="$(json_num "${VERIFIED_DIR}/l2-pool-exhausted.json" idle)"
LEAKED="$(json_num "${VERIFIED_DIR}/l2-pool-exhausted.json" leakedHeld)"
if [[ "${ACTIVE}" == "3" && "${IDLE}" == "0" && "${LEAKED}" == "3" ]]; then
  pass "三次泄漏后 active=3 idle=0 leakedHeld=3"
else
  fail "泄漏后池状态异常 active=${ACTIVE} idle=${IDLE} leakedHeld=${LEAKED}"
fi

log "== L3 池耗尽后正常接口超时 =="
set +e
HTTP_CODE="$(curl -sS -o "${VERIFIED_DIR}/l3-ok-timeout.json" -w '%{http_code}' --max-time 5 "${APP_URL}/api/ok")"
set -e
log "http=${HTTP_CODE} body=$(cat "${VERIFIED_DIR}/l3-ok-timeout.json")"
if [[ "${HTTP_CODE}" == "503" ]] && grep -q "Connection is not available" "${VERIFIED_DIR}/l3-ok-timeout.json"; then
  pass "池耗尽后 /api/ok 返回 503 且含 Connection is not available"
else
  fail "池耗尽后未看到预期超时 http=${HTTP_CODE}"
fi

log "== L4 等待期间 jstack 与 holders 栈 =="
curl -sS --max-time 4 "${APP_URL}/api/ok" >"${VERIFIED_DIR}/l4-ok-during-wait.json" &
WAIT_PID=$!
sleep 0.4
curl -sS "${APP_URL}/api/pool" >"${VERIFIED_DIR}/l4-pool-during-wait.json"
jstack "${PID}" >"${VERIFIED_DIR}/l4-jstack.txt"
python3 - "${VERIFIED_DIR}/l4-jstack.txt" "${VERIFIED_DIR}/l4-jstack-excerpt.txt" <<'PY'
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
    if "SimpleConnectionPool.borrow" in blob or "lab.leak.LeakApp" in blob:
        picked.append(blob)
open(dest, "w", encoding="utf-8").write("\n\n".join(picked) + ("\n" if picked else ""))
print(len(picked))
PY
wait "${WAIT_PID}" || true
WAITING="$(json_num "${VERIFIED_DIR}/l4-pool-during-wait.json" waiting)"
STACK_HIT=0
grep -q "SimpleConnectionPool.borrow" "${VERIFIED_DIR}/l4-jstack.txt" && STACK_HIT=1 || true
HOLDER_HIT=0
grep -q "borrowStack" "${VERIFIED_DIR}/l4-pool-during-wait.json" && HOLDER_HIT=1 || true
log "waiting=${WAITING} stackHit=${STACK_HIT}"
if [[ "${STACK_HIT}" -eq 1 && "${HOLDER_HIT}" -eq 1 ]]; then
  pass "jstack 能看到 SimpleConnectionPool.borrow，holders 记录了借出栈"
else
  fail "未抓到借连接等待栈或 holders waiting=${WAITING} stackHit=${STACK_HIT}"
fi

log "== L5 reset 后恢复 =="
curl -sS "${APP_URL}/api/reset" >"${VERIFIED_DIR}/l5-reset.json"
curl -sS "${APP_URL}/api/ok" >"${VERIFIED_DIR}/l5-ok-after-reset.json"
curl -sS "${APP_URL}/api/pool" >"${VERIFIED_DIR}/l5-pool-after-reset.json"
ACTIVE="$(json_num "${VERIFIED_DIR}/l5-pool-after-reset.json" active)"
IDLE="$(json_num "${VERIFIED_DIR}/l5-pool-after-reset.json" idle)"
if grep -q '"path":"ok"' "${VERIFIED_DIR}/l5-ok-after-reset.json" && [[ "${ACTIVE}" == "0" && "${IDLE}" == "3" ]]; then
  pass "reset 后正常接口恢复，active=0 idle=3"
else
  fail "reset 后未恢复 active=${ACTIVE} idle=${IDLE}"
fi

log "SUMMARY PASS=${PASS} FAIL=${FAIL}"
echo "PASS=${PASS} FAIL=${FAIL}" | tee "${VERIFIED_DIR}/verify-summary.txt"
[[ "${FAIL}" -eq 0 ]]
