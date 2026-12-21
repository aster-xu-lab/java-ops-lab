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

trap cleanup_all EXIT
cleanup_all

log "== 环境 =="
java -version 2>&1 | tee -a "${REPORT}"
log "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"

log "== 构建两份不可变制品 =="
"$(cd "$(dirname "$0")" && pwd)/build.sh" | tee -a "${REPORT}"
SHA_OLD="$(cat "${RELEASES_DIR}/1.0.0/app.jar.sha256")"
SHA_NEW="$(cat "${RELEASES_DIR}/1.1.0/app.jar.sha256")"
cp "${RELEASES_DIR}/1.0.0/app.jar.sha256" "${VERIFIED_DIR}/r0-sha-1.0.0.txt"
cp "${RELEASES_DIR}/1.1.0/app.jar.sha256" "${VERIFIED_DIR}/r0-sha-1.1.0.txt"
if [[ "${SHA_OLD}" != "${SHA_NEW}" ]]; then
  pass "1.0.0 与 1.1.0 的 JAR SHA-256 不同，制品未被覆盖"
else
  fail "两份制品哈希相同"
fi

log "== R1 原地发布再回滚 =="
"$(cd "$(dirname "$0")" && pwd)/demo-inplace.sh" | tee "${VERIFIED_DIR}/r1-inplace.txt" | tee -a "${REPORT}"
# demo 结束时已经 rollback，当前应是 1.0.0
V1="$(version_of "http://127.0.0.1:${INPLACE_PORT}/api/version")"
curl -sS "http://127.0.0.1:${INPLACE_PORT}/api/version" >"${VERIFIED_DIR}/r1-after-rollback.json"
if grep -q "deployed 1.0.0" "${VERIFIED_DIR}/r1-inplace.txt" \
  && grep -q "deployed 1.1.0" "${VERIFIED_DIR}/r1-inplace.txt" \
  && grep -q '"version":"1.1.0"' "${VERIFIED_DIR}/r1-inplace.txt" \
  && [[ "${V1}" == "1.0.0" ]]; then
  pass "原地发布 1.0.0 -> 1.1.0 -> 回滚 1.0.0"
else
  fail "原地回滚后版本不是 1.0.0，实际 ${V1}"
fi
stop_pidfile "${RUN_DIR}/inplace.pid"

log "== R2 蓝绿切流再切回 =="
"$(cd "$(dirname "$0")" && pwd)/demo-blue-green.sh" | tee "${VERIFIED_DIR}/r2-blue-green.txt" | tee -a "${REPORT}"
# 过程中分别记录三个时刻的版本
# demo 已把入口切回蓝，再手工走一遍并落盘关键响应
curl -sS -X POST "http://127.0.0.1:${BG_PROXY_PORT}/admin/backends?url=http://127.0.0.1:${BLUE_PORT}" >/dev/null
curl -sS "http://127.0.0.1:${BG_PROXY_PORT}/api/version" >"${VERIFIED_DIR}/r2-before.json"
curl -sS -X POST "http://127.0.0.1:${BG_PROXY_PORT}/admin/backends?url=http://127.0.0.1:${GREEN_PORT}" >/dev/null
curl -sS "http://127.0.0.1:${BG_PROXY_PORT}/api/version" >"${VERIFIED_DIR}/r2-after-switch.json"
curl -sS -X POST "http://127.0.0.1:${BG_PROXY_PORT}/admin/backends?url=http://127.0.0.1:${BLUE_PORT}" >/dev/null
curl -sS "http://127.0.0.1:${BG_PROXY_PORT}/api/version" >"${VERIFIED_DIR}/r2-after-rollback.json"
BLUE_V="$(python3 -c 'import json; print(json.load(open("'"${VERIFIED_DIR}/r2-before.json"'"))["version"])')"
GREEN_V="$(python3 -c 'import json; print(json.load(open("'"${VERIFIED_DIR}/r2-after-switch.json"'"))["version"])')"
BACK_V="$(python3 -c 'import json; print(json.load(open("'"${VERIFIED_DIR}/r2-after-rollback.json"'"))["version"])')"
# 旧颜色进程在切流期间一直活着
BLUE_DIRECT="$(version_of "http://127.0.0.1:${BLUE_PORT}/api/version")"
if [[ "${BLUE_V}" == "1.0.0" && "${GREEN_V}" == "1.1.0" && "${BACK_V}" == "1.0.0" && "${BLUE_DIRECT}" == "1.0.0" ]]; then
  pass "蓝绿切到 1.1.0 再切回 1.0.0，蓝实例全程未停"
else
  fail "蓝绿结果异常 before=${BLUE_V} switch=${GREEN_V} rollback=${BACK_V} blueDirect=${BLUE_DIRECT}"
fi
stop_pidfile "${RUN_DIR}/bg-proxy.pid"
stop_pidfile "${RUN_DIR}/blue.pid"
stop_pidfile "${RUN_DIR}/green.pid"

log "== R3 滚动发布可见新旧并存，再滚回 =="
"$(cd "$(dirname "$0")" && pwd)/demo-rolling.sh" | tee "${VERIFIED_DIR}/r3-rolling.txt" | tee -a "${REPORT}"
# 再手工做出“只替换 A”的并存窗口并采样
start_jar "1.0.0" "${ROLL_A_PORT}" "roll-a" "${RUN_DIR}/roll-a.pid" "${RUN_DIR}/roll-a-re.log"
start_jar "1.0.0" "${ROLL_B_PORT}" "roll-b" "${RUN_DIR}/roll-b.pid" "${RUN_DIR}/roll-b-re.log"
stop_pidfile "${RUN_DIR}/roll-proxy.pid"
java -cp "${OUT_DIR}/proxy-classes" lab.release.TrafficProxy \
  "${ROLL_PROXY_PORT}" \
  "http://127.0.0.1:${ROLL_A_PORT}" \
  "http://127.0.0.1:${ROLL_B_PORT}" \
  >"${RUN_DIR}/roll-proxy.log" 2>&1 &
echo $! >"${RUN_DIR}/roll-proxy.pid"
wait_http "http://127.0.0.1:${ROLL_PROXY_PORT}/health"
start_jar "1.1.0" "${ROLL_A_PORT}" "roll-a" "${RUN_DIR}/roll-a.pid" "${RUN_DIR}/roll-a-mix.log"
: >"${VERIFIED_DIR}/r3-mixed-window.txt"
for i in 1 2 3 4 5 6; do
  curl -sS "http://127.0.0.1:${ROLL_PROXY_PORT}/api/version" | tee -a "${VERIFIED_DIR}/r3-mixed-window.txt"
  echo | tee -a "${VERIFIED_DIR}/r3-mixed-window.txt" >/dev/null
done
MIX_OLD=0
MIX_NEW=0
grep -q '"version":"1.0.0"' "${VERIFIED_DIR}/r3-mixed-window.txt" && MIX_OLD=1 || true
grep -q '"version":"1.1.0"' "${VERIFIED_DIR}/r3-mixed-window.txt" && MIX_NEW=1 || true
start_jar "1.0.0" "${ROLL_A_PORT}" "roll-a" "${RUN_DIR}/roll-a.pid" "${RUN_DIR}/roll-a-back.log"
AFTER_A="$(version_of "http://127.0.0.1:${ROLL_A_PORT}/api/version")"
AFTER_B="$(version_of "http://127.0.0.1:${ROLL_B_PORT}/api/version")"
if [[ "${MIX_OLD}" -eq 1 && "${MIX_NEW}" -eq 1 && "${AFTER_A}" == "1.0.0" && "${AFTER_B}" == "1.0.0" ]]; then
  pass "滚动窗口同时看到 1.0.0 与 1.1.0，回滚后两实例都回到 1.0.0"
else
  fail "滚动并存或回滚失败 mixOld=${MIX_OLD} mixNew=${MIX_NEW} a=${AFTER_A} b=${AFTER_B}"
fi

log "SUMMARY PASS=${PASS} FAIL=${FAIL}"
echo "PASS=${PASS} FAIL=${FAIL}" | tee "${VERIFIED_DIR}/verify-summary.txt"
[[ "${FAIL}" -eq 0 ]]
