#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

need_redis
echo "== CLUSTER INFO =="
redis-cli -h 127.0.0.1 -p 7101 cluster info
echo "== CLUSTER NODES =="
redis-cli -h 127.0.0.1 -p 7101 cluster nodes
echo "== KEYSLOT user:1001 =="
redis-cli -h 127.0.0.1 -p 7101 cluster keyslot user:1001
echo "== SET/GET with -c =="
redis-cli -c -h 127.0.0.1 -p 7101 set user:1001 alice
redis-cli -c -h 127.0.0.1 -p 7101 get user:1001
echo "== 不用 -c 时可能看到 MOVED =="
redis-cli -h 127.0.0.1 -p 7101 get user:1001 || true
echo "== 主从 =="
redis-cli -h 127.0.0.1 -p 7101 info replication
