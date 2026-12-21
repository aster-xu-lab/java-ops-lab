#!/usr/bin/env bash
# 历史补充脚本：当时原实验依赖 -Xlog 与 ProcessHandle，JDK 8 不能直接通过。
# 现在原 01～09 脚本已按 JDK 主版本自动选择日志参数，并用 RuntimeMXBean 取 PID。
# 本脚本仍保留，便于对照旧口径；新验证请直接跑 scripts/run-all.sh。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
JAVA_HOME="${JAVA_HOME:-/usr/lib/jvm/java-8-openjdk-amd64}"
export JAVA_HOME
export PATH="$JAVA_HOME/bin:$PATH"
OUT="$ROOT/followup/jdk8/out"
mkdir -p "$OUT"
echo "java=$(java -version 2>&1 | head -1)"
echo "javac=$(javac -version 2>&1)"

compile_orig() {
  local lab="$1"
  mkdir -p "$OUT/$lab"
  javac -encoding UTF-8 -source 8 -target 8 -d "$OUT/$lab" \
    $(find "$ROOT/common/src" "$ROOT/$lab/src" -name '*.java' | sort)
}

echo "== 04 JDK8 GC 日志 =="
compile_orig 04-gc-log
GCLOG="$OUT/04-gc.txt"
rm -f "$GCLOG"
java -Xms32m -Xmx32m -XX:+UseG1GC \
  -XX:+PrintGCDetails -XX:+PrintGCDateStamps -Xloggc:"$GCLOG" \
  -cp "$OUT/04-gc-log" jvmlab.GcLogWorkload 40 80 65536 32 \
  | tee "$OUT/04-stdout.txt"
echo "--- GC 日志摘录 ---"
head -n 20 "$GCLOG"
pause_count=$(grep -c "GC pause" "$GCLOG" || true)
echo "jdk8_pause_lines=$pause_count"
if [[ "${pause_count:-0}" -lt 1 ]]; then
  echo "FAIL: JDK8 未看到 GC pause"
  exit 1
fi
echo "PASS: JDK8 PrintGCDetails 可读"

echo "== 05 JDK8 Serial/Parallel/G1 =="
compile_orig 05-pause-throughput
: >"$OUT/05-compare.txt"
for spec in "serial:-XX:+UseSerialGC" "parallel:-XX:+UseParallelGC" "g1:-XX:+UseG1GC"; do
  name="${spec%%:*}"
  flag="${spec#*:}"
  log="$OUT/05-${name}-gc.txt"
  rm -f "$log"
  stdout=$(java -Xms64m -Xmx64m $flag \
    -XX:+PrintGCDetails -XX:+PrintGCDateStamps -Xloggc:"$log" \
    -cp "$OUT/05-pause-throughput" jvmlab.PauseWorkload 80000 16384 256)
  echo "$stdout"
  wall=$(echo "$stdout" | sed -n 's/.*wall_ms=\([0-9]*\).*/\1/p')
  pauses=$(grep -c "GC pause\|\[GC" "$log" || true)
  echo "collector=$name wall_ms=$wall pause_or_gc_lines=$pauses" | tee -a "$OUT/05-compare.txt"
  if [[ "${pauses:-0}" -lt 1 ]]; then
    echo "FAIL: $name 未写出 GC 日志"
    exit 1
  fi
done
echo "PASS: JDK8 三个收集器均跑完"

echo "== 06 JDK8 CPU vs GC =="
mkdir -p "$OUT/jdk8-classes"
javac -encoding UTF-8 -source 8 -target 8 -d "$OUT/jdk8-classes" \
  "$ROOT/followup/jdk8/CpuVsGcJdk8.java"
sample() {
  local mode="$1"
  local flags="$2"
  local prefix="$OUT/06-$mode"
  # shellcheck disable=SC2086
  java $flags -cp "$OUT/jdk8-classes" followup.jdk8.CpuVsGcJdk8 "$mode" 12000 \
    >"${prefix}-stdout.txt" 2>"${prefix}-stderr.txt" &
  local pid=$!
  for _ in $(seq 1 50); do
    grep -q '^PID=' "${prefix}-stdout.txt" 2>/dev/null && break
    sleep 0.1
  done
  sleep 1
  jstat -gcutil "$pid" 1000 4 >"${prefix}-jstat.txt" || true
  wait "$pid" || true
  cat "${prefix}-jstat.txt"
  awk 'NR==1{for(i=1;i<=NF;i++) if($i=="YGC") y=i} NR>1{v=$y} END{print v+0}' "${prefix}-jstat.txt"
}
cpu_ygc=$(sample cpu "-Xms128m -Xmx128m" | tail -1)
gc_ygc=$(sample gc "-Xms16m -Xmx16m" | tail -1)
echo "对比: cpu_mode YGC=$cpu_ygc ; gc_mode YGC=$gc_ygc"
if [[ "${gc_ygc:-0}" -le "${cpu_ygc:-0}" ]]; then
  echo "FAIL: GC 模式 YGC 应更高"
  exit 1
fi
echo "PASS: JDK8 能用 jstat 区分 CPU 与频繁 GC"

echo "== 07 JDK8 诊断命令 =="
javac -encoding UTF-8 -source 8 -target 8 -d "$OUT/jdk8-classes" \
  "$ROOT/followup/jdk8/PidHold.java"
java -Xms64m -Xmx64m -XX:+UseG1GC -XX:NativeMemoryTracking=summary \
  -cp "$OUT/jdk8-classes" followup.jdk8.PidHold 12 16 \
  >"$OUT/07-stdout.txt" 2>"$OUT/07-stderr.txt" &
pid=$!
for _ in $(seq 1 50); do
  grep -q '^PID=' "$OUT/07-stdout.txt" 2>/dev/null && break
  sleep 0.1
done
sleep 0.5
app_pid=$(sed -n 's/^PID=//p' "$OUT/07-stdout.txt" | head -1)
{
  echo "===== jps -l ====="
  jps -l || true
  echo "===== jstat -gcutil $app_pid ====="
  jstat -gcutil "$app_pid"
  echo "===== jcmd $app_pid VM.flags ====="
  jcmd "$app_pid" VM.flags
  echo "===== jcmd $app_pid GC.heap_info ====="
  jcmd "$app_pid" GC.heap_info
  echo "===== jmap -histo $app_pid | head ====="
  jmap -histo "$app_pid" | head -n 20
} | tee "$OUT/07-diag.txt"
wait "$pid" || true
grep -q "garbage-first heap" "$OUT/07-diag.txt"
grep -q "\\[B" "$OUT/07-diag.txt"
echo "PASS: JDK8 jstat / jcmd / jmap 打到存活进程"

echo "== 08 JDK8 调参回滚 =="
compile_orig 08-tune-rollback
: >"$OUT/08-cases.txt"
run_case() {
  local name="$1"
  local flags="$2"
  local log="$OUT/08-${name}-gc.txt"
  rm -f "$log"
  # shellcheck disable=SC2086
  stdout=$(java $flags -XX:+PrintGCDetails -XX:+PrintGCDateStamps -Xloggc:"$log" \
    -cp "$OUT/08-tune-rollback" jvmlab.TuneWorkload 50000 16384 128)
  echo "$stdout"
  wall=$(echo "$stdout" | sed -n 's/.*wall_ms=\([0-9]*\).*/\1/p')
  pauses=$(grep -c "GC pause" "$log" || true)
  echo "case=$name wall_ms=$wall pause_lines=$pauses flags=$flags" | tee -a "$OUT/08-cases.txt"
}
run_case baseline "-Xms32m -Xmx32m -XX:+UseG1GC"
run_case candidate "-Xms96m -Xmx96m -XX:+UseG1GC"
run_case rollback "-Xms32m -Xmx32m -XX:+UseG1GC"
echo "PASS: JDK8 完成基线 → 候选 → 回滚"
echo "jdk8-followup: 全部通过"
