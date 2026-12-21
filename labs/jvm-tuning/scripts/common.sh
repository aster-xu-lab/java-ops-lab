#!/usr/bin/env bash
# 公共函数：检查 JDK、编译、按 JDK 主版本选择 GC 日志参数、解析 Pause。
set -euo pipefail

need_jdk() {
  command -v java >/dev/null || { echo "需要 java"; exit 1; }
  command -v javac >/dev/null || { echo "需要 javac（完整 JDK，不是 JRE）"; exit 1; }
}

lab_root() {
  # 调用方脚本所在实验目录
  cd "$(dirname "${BASH_SOURCE[1]}")" && pwd
}

# 打印当前 java 的主版本：8、11、17、21 ...
java_major() {
  local raw
  raw="$(java -version 2>&1 | awk -F '"' '/version/ {print $2; exit}')"
  if [[ "$raw" == 1.* ]]; then
    echo "${raw#1.}" | cut -d. -f1
  else
    echo "$raw" | cut -d. -f1
  fi
}

# 向调用方数组追加 GC 日志参数。JDK 8 用 PrintGCDetails；JDK 9+ 用统一日志。
# 用法：gc_log_args LOGFILE GC_LOG_ARGS
gc_log_args() {
  local log="$1"
  local -n _out="$2"
  local major
  major="$(java_major)"
  if [[ "$major" -ge 9 ]]; then
    _out=(-Xlog:gc*:file="$log":time,uptime,level,tags)
  else
    _out=(-XX:+PrintGCDetails -XX:+PrintGCDateStamps -Xloggc:"$log")
  fi
}

gc_log_style() {
  local major
  major="$(java_major)"
  if [[ "$major" -ge 9 ]]; then
    echo "unified"
  else
    echo "jdk8"
  fi
}

compile_with_common() {
  local lab_dir="$1"
  local module_root
  module_root="$(cd "$lab_dir/.." && pwd)"
  mkdir -p "$lab_dir/out/classes"
  # shellcheck disable=SC2046
  javac -encoding UTF-8 -d "$lab_dir/out/classes" \
    $(find "$module_root/common/src" "$lab_dir/src" -name '*.java' | sort)
}

# 从 GC 日志提取 Pause 耗时（毫秒），打印：count sum max
# 同时识别 JDK 9+ 统一日志（Pause ... 1.234ms）和 JDK 8 PrintGCDetails（..., 0.0012345 secs）。
summarize_pauses() {
  local log="$1"
  python3 - "$log" <<'PY'
import re, sys
path = sys.argv[1]
unified = re.compile(r"Pause .*? ([0-9]+(?:\.[0-9]+)?)ms\s*$")
# JDK 8 Serial/Parallel 行里有嵌套 [DefNew]/[PSYoungGen]，不能用 [^\]]* 截断。
# 取 [Times: 之前最后一个 “x.xxx secs]”，那是整次 GC 的停顿。
jdk8_secs = re.compile(r"([0-9]+(?:\.[0-9]+)?)\s*secs\]")
vals = []
with open(path, encoding="utf-8", errors="replace") as f:
    for line in f:
        raw = line.rstrip()
        if "[gc" in raw or " GC(" in raw:
            if "Pause" not in raw:
                continue
            m = unified.search(raw)
            if m:
                vals.append(float(m.group(1)))
            continue
        # JDK 8：只要顶层 GC 行
        if "[GC" not in raw and "[Full GC" not in raw:
            continue
        stripped = raw.lstrip()
        if not (
            stripped.startswith("[GC")
            or stripped.startswith("[Full GC")
            or ": [GC" in raw
            or ": [Full GC" in raw
        ):
            continue
        body = raw.split("[Times:")[0]
        found = jdk8_secs.findall(body)
        if found:
            vals.append(float(found[-1]) * 1000.0)
if not vals:
    print("0 0.000 0.000")
else:
    print(f"{len(vals)} {sum(vals):.3f} {max(vals):.3f}")
PY
}

count_gc_kind() {
  local log="$1"
  local needle="$2"
  grep -c "$needle" "$log" || true
}

# 摘录 Pause / 顶层 GC 行，供实验打印
excerpt_gc_pauses() {
  local log="$1"
  if grep -q " GC(" "$log" || grep -q "\[gc" "$log"; then
    grep "Pause" "$log" | grep " GC(" || true
  else
    grep -E "\[GC pause|\[Full GC|\[GC \(|\[GC remark|\[GC cleanup" "$log" || true
  fi
}

count_young_gc() {
  local log="$1"
  local n
  n=$(grep -c "Pause Young" "$log" || true)
  if [[ "${n:-0}" -gt 0 ]]; then
    echo "$n"
    return
  fi
  grep -c "(young)" "$log" || true
}

count_full_gc() {
  local log="$1"
  local n
  n=$(grep -c "Pause Full" "$log" || true)
  if [[ "${n:-0}" -gt 0 ]]; then
    echo "$n"
    return
  fi
  grep -c "Full GC" "$log" || true
}

# 探测某个收集器开关能否启动当前 java。成功返回 0。
collector_starts() {
  local flag="$1"
  java "$flag" -version >/dev/null 2>&1
}
