#!/usr/bin/env bash
set -euo pipefail
LAB_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../scripts/common.sh
source "$LAB_DIR/../scripts/common.sh"
need_jdk
compile_with_common "$LAB_DIR"
mkdir -p "$LAB_DIR/out"

echo "== 07 常用诊断命令 =="
java -Xms64m -Xmx64m \
  -XX:+UseG1GC \
  -XX:NativeMemoryTracking=summary \
  -cp "$LAB_DIR/out/classes" jvmlab.HoldMemory 12 18 \
  >"$LAB_DIR/out/app-stdout.txt" 2>"$LAB_DIR/out/app-stderr.txt" &
pid=$!

for _ in $(seq 1 50); do
  if grep -q '^PID=' "$LAB_DIR/out/app-stdout.txt" 2>/dev/null; then
    break
  fi
  sleep 0.1
done
sleep 0.5

{
  echo "===== jps -l ====="
  jps -l || true
  echo "===== jstat -gcutil $pid ====="
  jstat -gcutil "$pid"
  echo "===== jcmd $pid VM.flags ====="
  jcmd "$pid" VM.flags
  echo "===== jcmd $pid GC.heap_info ====="
  jcmd "$pid" GC.heap_info
  echo "===== jcmd $pid VM.native_memory summary ====="
  jcmd "$pid" VM.native_memory summary
  echo "===== jcmd $pid Thread.print (head) ====="
  jcmd "$pid" Thread.print | head -n 40
  echo "===== jmap -histo $pid | head ====="
  jmap -histo "$pid" | head -n 20
} | tee "$LAB_DIR/out/diag.txt"

wait "$pid" || true

need() {
  local needle="$1"
  if ! grep -q "$needle" "$LAB_DIR/out/diag.txt"; then
    echo "FAIL: 诊断输出缺少: $needle"
    exit 1
  fi
}
need "S0"
need "garbage-first heap"
need "Native Memory Tracking"
need "HoldMemory"
need "\\[B"
echo "PASS: jstat / jcmd / jmap 均打到存活进程"
