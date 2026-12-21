#!/usr/bin/env bash
# 本地最小流水线：Maven 门禁、Gradle 门禁、JAR 冒烟、密钥扫描。
# 有 Docker 时额外构建镜像；无 Docker 时打印限制并继续。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
APP_DIR="${ROOT}/labs/java-cicd/app"
GRADLE_DIR="${ROOT}/labs/java-cicd/gradle-sample"
SCRIPT_DIR="${ROOT}/labs/java-cicd/scripts"
RUN_DIR="${ROOT}/labs/java-cicd/.run"
mkdir -p "${RUN_DIR}"

echo "==== 1/5 Maven verify ===="
(cd "${APP_DIR}" && ./mvnw -B verify)

echo "==== 2/5 Gradle check ===="
(cd "${GRADLE_DIR}" && ./gradlew --no-daemon check jar)

echo "==== 3/5 JAR 冒烟（dev） ===="
"${SCRIPT_DIR}/smoke-jar.sh" "${APP_DIR}/target/cicd-demo-1.0.0.jar"

echo "==== 4/5 prod 缺密钥时就绪检查应失败 ===="
PORT=18081
LOG="${RUN_DIR}/prod-no-token.log"
java -jar "${APP_DIR}/target/cicd-demo-1.0.0.jar" \
  --server.port="${PORT}" \
  --spring.profiles.active=prod >"${LOG}" 2>&1 &
PID=$!
READY=0
for i in $(seq 1 40); do
  if curl -fsS "http://127.0.0.1:${PORT}/actuator/health/liveness" >/dev/null 2>&1; then
    READY=1
    break
  fi
  sleep 1
done
if [[ "${READY}" -ne 1 ]]; then
  echo "prod 实例未能启动" >&2
  cat "${LOG}" >&2
  kill "${PID}" || true
  exit 1
fi
HTTP_CODE="$(curl -s -o /tmp/prod-ready.json -w '%{http_code}' "http://127.0.0.1:${PORT}/actuator/health/readiness")"
kill "${PID}" || true
wait "${PID}" 2>/dev/null || true
echo "prod 无 Token 时 readiness HTTP=${HTTP_CODE}"
if [[ "${HTTP_CODE}" != "503" ]]; then
  echo "预期 503，实际 ${HTTP_CODE}" >&2
  cat /tmp/prod-ready.json >&2
  exit 1
fi

echo "==== 5/5 密钥扫描 ===="
"${SCRIPT_DIR}/scan-secrets.sh"

if command -v docker >/dev/null 2>&1; then
  echo "==== 可选：Docker 构建与冒烟 ===="
  (cd "${APP_DIR}" && docker build -t cicd-demo:local .)
  docker rm -f cicd-demo-local >/dev/null 2>&1 || true
  docker run -d --name cicd-demo-local \
    -e SPRING_PROFILES_ACTIVE=prod \
    -e APP_API_TOKEN=local-dummy-token \
    -p 18082:8080 \
    cicd-demo:local
  OK=0
  for i in $(seq 1 40); do
    if curl -fsS http://127.0.0.1:18082/actuator/health/readiness | grep -q '"status":"UP"'; then
      OK=1
      break
    fi
    sleep 2
  done
  docker logs cicd-demo-local || true
  docker rm -f cicd-demo-local >/dev/null 2>&1 || true
  if [[ "${OK}" -ne 1 ]]; then
    echo "Docker 冒烟失败" >&2
    exit 1
  fi
  echo "Docker 冒烟通过"
else
  echo "==== 跳过 Docker：当前环境没有 docker 命令 ===="
  echo "限制：镜像分层、HEALTHCHECK、容器内 prod 启动未在本机验证。GitHub Actions 的 docker-smoke 作业会在有 Docker 的 runner 上执行。"
fi

echo "本地最小流水线完成"
