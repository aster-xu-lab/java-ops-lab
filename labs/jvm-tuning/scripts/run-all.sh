#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

labs=(
  01-heap-oom
  02-metaspace
  03-direct-memory
  04-gc-log
  05-pause-throughput
  06-cpu-vs-gc
  07-diag-commands
  08-tune-rollback
  09-stack-overflow
  10-low-pause-gc
)

fail=0
for lab in "${labs[@]}"; do
  echo
  echo "########## $lab ##########"
  if ! timeout 180 "$ROOT/$lab/run.sh"; then
    echo "LAB FAILED: $lab"
    fail=1
  fi
done

echo
if [[ "$fail" -ne 0 ]]; then
  echo "run-all: 有实验失败"
  exit 1
fi
echo "run-all: 全部通过"
