#!/usr/bin/env bash
set -euo pipefail
LAB_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../scripts/common.sh
source "$LAB_DIR/../scripts/common.sh"
need_jdk
compile_with_common "$LAB_DIR"
mkdir -p "$LAB_DIR/out"

cpu_ticks() {
  local pid="$1"
  # utime + stime，单位 clock ticks
  awk '{print $14+$15}' "/proc/$pid/stat"
}

sample_mode() {
  local mode="$1"
  local jvm_flags="$2"
  local out_prefix="$LAB_DIR/out/$mode"
  echo "-- mode=$mode flags=$jvm_flags --"

  # shellcheck disable=SC2086
  java $jvm_flags -cp "$LAB_DIR/out/classes" jvmlab.CpuVsGc "$mode" 12000 \
    >"${out_prefix}-stdout.txt" 2>"${out_prefix}-stderr.txt" &
  local pid=$!

  # 等 PID 行
  for _ in $(seq 1 50); do
    if grep -q '^PID=' "${out_prefix}-stdout.txt" 2>/dev/null; then
      break
    fi
    sleep 0.1
  done
  sleep 1

  local t1 c1 t2 c2
  t1=$(cpu_ticks "$pid")
  jstat -gcutil "$pid" 1000 4 >"${out_prefix}-jstat.txt" || true
  c1=$(cpu_ticks "$pid")
  sleep 2
  if kill -0 "$pid" 2>/dev/null; then
    t2=$(cpu_ticks "$pid")
    c2=$t2
  else
    t2=$c1
    c2=$c1
  fi
  wait "$pid" || true

  echo "jstat:"
  cat "${out_prefix}-jstat.txt"
  local ygc fgc
  # jstat -gcutil 列：S0 S1 E O M CCS YGC YGCT FGC ...
  ygc=$(awk 'NR==1{for(i=1;i<=NF;i++) if($i=="YGC") y=i} NR>1{v=$y} END{print v+0}' "${out_prefix}-jstat.txt")
  fgc=$(awk 'NR==1{for(i=1;i<=NF;i++) if($i=="FGC") y=i} NR>1{v=$y} END{print v+0}' "${out_prefix}-jstat.txt")
  local ticks_delta=$((c2 - t1))
  echo "mode=$mode ygc=$ygc fgc=$fgc cpu_ticks_delta=$ticks_delta" | tee "${out_prefix}-summary.txt"
}

echo "== 06 CPU 高 vs 频繁 GC =="
# CPU 模式给足堆，避免 GC 掺进来
sample_mode cpu "-Xms128m -Xmx128m"
# GC 模式把堆缩小，迫使频繁 Young GC
sample_mode gc "-Xms16m -Xmx16m"

cpu_ygc=$(sed -n 's/.*ygc=\([0-9][0-9]*\).*/\1/p' "$LAB_DIR/out/cpu-summary.txt")
gc_ygc=$(sed -n 's/.*ygc=\([0-9][0-9]*\).*/\1/p' "$LAB_DIR/out/gc-summary.txt")
cpu_ticks=$(sed -n 's/.*cpu_ticks_delta=\([0-9][0-9]*\).*/\1/p' "$LAB_DIR/out/cpu-summary.txt")
gc_ticks=$(sed -n 's/.*cpu_ticks_delta=\([0-9][0-9]*\).*/\1/p' "$LAB_DIR/out/gc-summary.txt")

echo "对比: cpu_mode YGC=$cpu_ygc ticks=$cpu_ticks ; gc_mode YGC=$gc_ygc ticks=$gc_ticks"

if [[ "${gc_ygc:-0}" -le "${cpu_ygc:-0}" ]]; then
  echo "FAIL: GC 模式的 YGC 应明显高于 CPU 模式"
  exit 1
fi
if [[ "${cpu_ticks:-0}" -le 0 ]]; then
  echo "FAIL: CPU 模式应观察到进程 CPU tick 增长"
  exit 1
fi
echo "PASS: CPU 模式 GC 安静；GC 模式 YGC 明显增加"
