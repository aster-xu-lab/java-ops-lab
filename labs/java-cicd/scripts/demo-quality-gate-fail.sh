#!/usr/bin/env bash
# 故意把覆盖率门槛抬到 99%，演示质量门禁失败时流水线应如何中断。
set -euo pipefail

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../app" && pwd)"
cd "${APP_DIR}"

echo "使用 jacoco.line.minimum=0.99 运行 verify，预期失败"
set +e
./mvnw -B verify -Djacoco.line.minimum=0.99
STATUS=$?
set -e

if [[ "${STATUS}" -eq 0 ]]; then
  echo "门禁未按预期失败，请检查 JaCoCo 配置" >&2
  exit 1
fi

echo "质量门禁已按预期失败，退出码=${STATUS}"
exit 0
