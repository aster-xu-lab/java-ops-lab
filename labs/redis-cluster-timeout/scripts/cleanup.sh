#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

stop_app
stop_standalone
stop_cluster
echo "cleanup done"
