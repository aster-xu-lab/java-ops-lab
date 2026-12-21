#!/usr/bin/env bash
# 复现三个场景，抓 jstack 与状态，写入 evidence/verified/。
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

excerpt_threads() {
  local src="$1"
  local dest="$2"
  shift 2
  python3 - "$src" "$dest" "$@" <<'PY'
import sys
src, dest = sys.argv[1], sys.argv[2]
needles = sys.argv[3:]
text = open(src, encoding="utf-8", errors="replace").read().splitlines()
blocks = []
cur = []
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
    if any(n in blob for n in needles):
        picked.append(blob)
open(dest, "w", encoding="utf-8").write("\n\n".join(picked) + ("\n" if picked else ""))
print(len(picked))
PY
}

trap cleanup_all EXIT
compile_lab
cleanup_all

log "== 环境 =="
java -version 2>&1 | tee -a "${REPORT}"
log "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# ----- 活锁 -----
log "== C1 活锁 =="
STATUS="${RUN_DIR}/livelock-status.txt"
rm -f "${STATUS}"
java -cp "${CLASSES_DIR}" lab.concurrency.LivelockDemo "${STATUS}" \
  >"${RUN_DIR}/livelock.stdout" 2>"${RUN_DIR}/livelock.stderr" &
echo $! >"${RUN_DIR}/livelock.pid"
wait_file "${STATUS}"
sleep 2
PID="$(cat "${RUN_DIR}/livelock.pid")"
dump_jstack "${PID}" "${VERIFIED_DIR}/c1-livelock-jstack.txt"
cp "${STATUS}" "${VERIFIED_DIR}/c1-livelock-status.txt"
excerpt_threads "${VERIFIED_DIR}/c1-livelock-jstack.txt" \
  "${VERIFIED_DIR}/c1-livelock-excerpt.txt" "livelock-worker" >/dev/null
PROGRESS="$(awk -F'[= ]' '/progress=/{print $2; exit}' "${STATUS}")"
RETRIES="$(sed -n 's/.*retries=\([0-9]*\).*/\1/p' "${STATUS}")"
DEADLOCK=0
grep -q "Found one Java-level deadlock" "${VERIFIED_DIR}/c1-livelock-jstack.txt" && DEADLOCK=1 || true
WORKER_HIT=0
grep -q "livelock-worker-a" "${VERIFIED_DIR}/c1-livelock-jstack.txt" && WORKER_HIT=1 || true
log "progress=${PROGRESS} retries=${RETRIES} deadlock=${DEADLOCK}"
if [[ "${PROGRESS}" == "0" && "${RETRIES}" -gt 0 && "${DEADLOCK}" -eq 0 && "${WORKER_HIT}" -eq 1 ]]; then
  pass "活锁 progress=0、retries>0、无 deadlock、jstack 能看到工人线程"
else
  fail "活锁现象不符合预期 progress=${PROGRESS} retries=${RETRIES} deadlock=${DEADLOCK}"
fi
stop_pidfile "${RUN_DIR}/livelock.pid"

# ----- 饥饿 -----
log "== C2 线程饥饿 =="
STATUS="${RUN_DIR}/starvation-status.txt"
rm -f "${STATUS}"
java -cp "${CLASSES_DIR}" lab.concurrency.StarvationDemo "${STATUS}" 4 \
  >"${RUN_DIR}/starvation.stdout" 2>"${RUN_DIR}/starvation.stderr" &
echo $! >"${RUN_DIR}/starvation.pid"
wait_file "${STATUS}"
sleep 2
PID="$(cat "${RUN_DIR}/starvation.pid")"
dump_jstack "${PID}" "${VERIFIED_DIR}/c2-starvation-jstack.txt"
cp "${STATUS}" "${VERIFIED_DIR}/c2-starvation-status.txt"
excerpt_threads "${VERIFIED_DIR}/c2-starvation-jstack.txt" \
  "${VERIFIED_DIR}/c2-starvation-excerpt.txt" "starve-victim" "starve-greedy" >/dev/null
GREEDY="$(sed -n 's/.*greedy=\([0-9]*\).*/\1/p' "${STATUS}")"
VICTIM="$(sed -n 's/.*victim=\([0-9]*\).*/\1/p' "${STATUS}")"
DEADLOCK=0
grep -q "Found one Java-level deadlock" "${VERIFIED_DIR}/c2-starvation-jstack.txt" && DEADLOCK=1 || true
VICTIM_STACK=0
grep -q "starve-victim" "${VERIFIED_DIR}/c2-starvation-jstack.txt" && VICTIM_STACK=1 || true
log "greedy=${GREEDY} victim=${VICTIM} deadlock=${DEADLOCK}"
# 饥饿：贪婪计数明显高于受害者。不要求 victim 必须为 0，调度器仍可能偶尔让受害者得手。
if [[ "${GREEDY}" -gt 0 && "${VICTIM}" -ge 0 && "${GREEDY}" -gt $((VICTIM * 20)) && "${DEADLOCK}" -eq 0 && "${VICTIM_STACK}" -eq 1 ]]; then
  pass "饥饿 greedy 明显高于 victim，无 deadlock，jstack 能看到 starve-victim"
else
  fail "饥饿现象不符合预期 greedy=${GREEDY} victim=${VICTIM} deadlock=${DEADLOCK}"
fi
stop_pidfile "${RUN_DIR}/starvation.pid"

# ----- 错误锁顺序 -----
log "== C3 错误锁顺序 =="
# 先跑 ordered 对照
STATUS_OK="${RUN_DIR}/lock-order-ordered-status.txt"
rm -f "${STATUS_OK}"
java -cp "${CLASSES_DIR}" lab.concurrency.WrongLockOrderDemo "${STATUS_OK}" ordered 40 \
  >"${RUN_DIR}/lock-order-ordered.stdout" 2>"${RUN_DIR}/lock-order-ordered.stderr"
cp "${STATUS_OK}" "${VERIFIED_DIR}/c3-ordered-status.txt"
cp "${RUN_DIR}/lock-order-ordered.stdout" "${VERIFIED_DIR}/c3-ordered-stdout.txt"
ORDERED_MS="$(sed -n 's/.*elapsedMs=\([0-9]*\).*/\1/p' "${STATUS_OK}" | tail -n 1)"
ORDERED_RETRY="$(sed -n 's/.*retries=\([0-9]*\).*/\1/p' "${STATUS_OK}" | tail -n 1)"
ORDERED_OK="$(sed -n 's/.*success=\([0-9]*\).*/\1/p' "${STATUS_OK}" | tail -n 1)"

STATUS_BAD="${RUN_DIR}/lock-order-wrong-status.txt"
rm -f "${STATUS_BAD}"
java -cp "${CLASSES_DIR}" lab.concurrency.WrongLockOrderDemo "${STATUS_BAD}" wrong 40 \
  >"${RUN_DIR}/lock-order-wrong.stdout" 2>"${RUN_DIR}/lock-order-wrong.stderr" &
echo $! >"${RUN_DIR}/wrong-order.pid"
wait_file "${STATUS_BAD}"
sleep 1
PID="$(cat "${RUN_DIR}/wrong-order.pid")"
if kill -0 "${PID}" 2>/dev/null; then
  dump_jstack "${PID}" "${VERIFIED_DIR}/c3-wrong-jstack.txt"
  excerpt_threads "${VERIFIED_DIR}/c3-wrong-jstack.txt" \
    "${VERIFIED_DIR}/c3-wrong-excerpt.txt" "order-worker" >/dev/null
else
  echo "process already exited before jstack" >"${VERIFIED_DIR}/c3-wrong-jstack.txt"
  echo "process already exited before jstack" >"${VERIFIED_DIR}/c3-wrong-excerpt.txt"
fi
wait "${PID}" || true
rm -f "${RUN_DIR}/wrong-order.pid"
cp "${STATUS_BAD}" "${VERIFIED_DIR}/c3-wrong-status.txt"
cp "${RUN_DIR}/lock-order-wrong.stdout" "${VERIFIED_DIR}/c3-wrong-stdout.txt"
WRONG_MS="$(sed -n 's/.*elapsedMs=\([0-9]*\).*/\1/p' "${STATUS_BAD}" | tail -n 1)"
WRONG_RETRY="$(sed -n 's/.*retries=\([0-9]*\).*/\1/p' "${STATUS_BAD}" | tail -n 1)"
WRONG_OK="$(sed -n 's/.*success=\([0-9]*\).*/\1/p' "${STATUS_BAD}" | tail -n 1)"
DEADLOCK=0
grep -q "Found one Java-level deadlock" "${VERIFIED_DIR}/c3-wrong-jstack.txt" && DEADLOCK=1 || true
log "ordered success=${ORDERED_OK} retries=${ORDERED_RETRY} elapsedMs=${ORDERED_MS}"
log "wrong   success=${WRONG_OK} retries=${WRONG_RETRY} elapsedMs=${WRONG_MS} deadlock=${DEADLOCK}"

if [[ "${ORDERED_OK}" == "80" && "${WRONG_OK}" == "80" && "${WRONG_RETRY}" -gt 0 && "${DEADLOCK}" -eq 0 ]]; then
  pass "错误锁顺序能完成但 retries>0 且无 deadlock；统一顺序对照已跑完"
else
  fail "锁顺序对照不符合预期 ordered=${ORDERED_OK}/${ORDERED_RETRY} wrong=${WRONG_OK}/${WRONG_RETRY} deadlock=${DEADLOCK}"
fi

if [[ "${WRONG_MS}" -gt "${ORDERED_MS}" ]]; then
  pass "错误锁顺序墙钟长于统一顺序（${WRONG_MS}ms > ${ORDERED_MS}ms）"
else
  fail "错误锁顺序没有比统一顺序更慢 wrong=${WRONG_MS} ordered=${ORDERED_MS}"
fi

log "SUMMARY PASS=${PASS} FAIL=${FAIL}"
echo "PASS=${PASS} FAIL=${FAIL}" | tee "${VERIFIED_DIR}/verify-summary.txt"
[[ "${FAIL}" -eq 0 ]]
