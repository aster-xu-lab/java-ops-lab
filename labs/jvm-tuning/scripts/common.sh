#!/usr/bin/env bash
# 公共函数：检查 JDK、编译、解析 GC 日志中的 Pause 行。
set -euo pipefail

need_jdk() {
  command -v java >/dev/null || { echo "需要 java"; exit 1; }
  command -v javac >/dev/null || { echo "需要 javac（完整 JDK，不是 JRE）"; exit 1; }
}

lab_root() {
  # 调用方脚本所在实验目录
  cd "$(dirname "${BASH_SOURCE[1]}")" && pwd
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

# 从统一日志提取 Pause 行的耗时（毫秒），打印：count sum max
summarize_pauses() {
  local log="$1"
  python3 - "$log" <<'PY'
import re, sys
path = sys.argv[1]
pat = re.compile(r"Pause .*? ([0-9]+(?:\.[0-9]+)?)ms\s*$")
vals = []
with open(path, encoding="utf-8", errors="replace") as f:
    for line in f:
        if "Pause" not in line:
            continue
        # 只要 gc 汇总行，避免 safepoint 等其它 Pause 字样
        if "[gc" not in line and " GC(" not in line:
            continue
        m = pat.search(line.rstrip())
        if m:
            vals.append(float(m.group(1)))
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
