#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

stop_standalone || true
stop_sentinel_group || true
stop_migrate_cluster || true
stop_partition_cluster || true
echo "cleanup done"
