#!/usr/bin/env bash
# 用法: diagnose.sh [pid] [tag]
# 打两次 jstack、一次 jstat、线程状态分布。
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

PID="${1:-}"
TAG="${2:-diag}"
if [[ -z "${PID}" ]]; then
  PID="$(app_pid)"
fi

TS="$(date +%Y%m%d-%H%M%S)"
OUT1="${EVIDENCE_DIR}/${TAG}-jstack-${TS}-1.txt"
OUT2="${EVIDENCE_DIR}/${TAG}-jstack-${TS}-2.txt"
JSTAT="${EVIDENCE_DIR}/${TAG}-jstat-${TS}.txt"

jstack_dump "${PID}" "${OUT1}"
sleep 3
jstack_dump "${PID}" "${OUT2}"
jstat -gcutil "${PID}" 1000 5 >"${JSTAT}" || true

echo "pid=${PID}"
echo "jstack1=${OUT1}"
echo "jstack2=${OUT2}"
echo "jstat=${JSTAT}"
echo "======== 线程状态分布 ========"
grep 'java.lang.Thread.State' "${OUT1}" "${OUT2}" | sort | uniq -c | sort -rn || true
echo "======== 死锁关键字 ========"
grep -n 'Found one Java-level deadlock' "${OUT1}" "${OUT2}" || echo "(无 Java 级死锁关键字)"
