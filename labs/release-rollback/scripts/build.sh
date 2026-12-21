#!/usr/bin/env bash
# 构建互不覆盖的两份制品：1.0.0 与 1.1.0。
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "$0")" && pwd)/common.sh"
need_jdk

build_one() {
  local version="$1"
  local work="${OUT_DIR}/build-${version}"
  rm -rf "${work}"
  mkdir -p "${work}/src/lab/release" "${work}/classes" "${RELEASES_DIR}/${version}"
  cp "${ROOT_DIR}/src/lab/release/ReleaseApp.java" "${work}/src/lab/release/"
  cat >"${work}/src/lab/release/BuildInfo.java" <<EOF
package lab.release;
public final class BuildInfo {
    public static final String VERSION = "${version}";
    private BuildInfo() {}
}
EOF
  javac -encoding UTF-8 -d "${work}/classes" \
    "${work}/src/lab/release/BuildInfo.java" \
    "${work}/src/lab/release/ReleaseApp.java"
  jar --create --file "${RELEASES_DIR}/${version}/app.jar" \
    --main-class lab.release.ReleaseApp \
    -C "${work}/classes" .
  sha256sum "${RELEASES_DIR}/${version}/app.jar" | awk '{print $1}' \
    >"${RELEASES_DIR}/${version}/app.jar.sha256"
  echo "built ${version} sha256=$(cat "${RELEASES_DIR}/${version}/app.jar.sha256")"
}

build_one "1.0.0"
build_one "1.1.0"

# 代理单独编译，不随业务版本切换
mkdir -p "${OUT_DIR}/proxy-classes"
javac -encoding UTF-8 -d "${OUT_DIR}/proxy-classes" \
  "${ROOT_DIR}/src/lab/release/TrafficProxy.java"
echo "built proxy"
