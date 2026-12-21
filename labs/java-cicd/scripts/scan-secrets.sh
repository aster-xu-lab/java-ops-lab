#!/usr/bin/env bash
# 教学用轻量扫描：拦截明显把密钥写进仓库的形态。不能替代专业密钥扫描。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
PATTERN='(AKIA[0-9A-Z]{16}|BEGIN (RSA |OPENSSH |EC )?PRIVATE KEY|ghp_[A-Za-z0-9]{20,}|xox[baprs]-)'

if grep -R -n -I -E "${PATTERN}" "${ROOT}" \
  --exclude-dir=.git \
  --exclude-dir=target \
  --exclude-dir=build \
  --exclude-dir=.gradle \
  --exclude-dir=.run \
  --exclude='*.md' \
  --exclude='mvnw' \
  --exclude='mvnw.cmd' \
  --exclude='gradlew' \
  --exclude='gradlew.bat' \
  --exclude='gradle-wrapper.jar' \
  >/tmp/cicd-secret-scan.txt; then
  echo "发现疑似密钥，请移出仓库并轮换："
  cat /tmp/cicd-secret-scan.txt
  exit 1
fi

echo "未发现脚本所覆盖的明显密钥形态"
