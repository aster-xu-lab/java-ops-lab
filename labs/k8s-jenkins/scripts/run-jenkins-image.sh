#!/usr/bin/env bash
# 让本地 Jenkins 跑通现有 Jenkinsfile 的 Image 阶段。
# 做法：挂载宿主机 docker.sock，并把 docker CLI 放到容器 /usr/bin/docker。
# 这不是容器内独立 dockerd，Jenkins 实际调用的是宿主机 Docker。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
EVIDENCE="$ROOT/labs/k8s-jenkins/evidence/verified-bg-canary"
JOB=java-cicd-image
IMAGE=jenkins/jenkins:lts-jdk21
NAME=jenkins-k8s-lab-image
BRANCH="$(git -C "$ROOT" rev-parse --abbrev-ref HEAD)"

mkdir -p "$EVIDENCE"

DOCKER=(docker)
if ! docker info >/dev/null 2>&1; then
  DOCKER=(sudo docker)
fi

if ! "${DOCKER[@]}" info >/dev/null 2>&1; then
  sudo dockerd >/tmp/dockerd.log 2>&1 &
  for _ in $(seq 1 30); do
    sudo docker info >/dev/null 2>&1 && break
    sleep 1
  done
  DOCKER=(sudo docker)
fi

if [[ ! -S /var/run/docker.sock ]]; then
  echo "缺少 /var/run/docker.sock，无法把宿主机 Docker 交给 Jenkins" >&2
  exit 1
fi

DOCKER_GID="$(stat -c %g /var/run/docker.sock)"
HOST_DOCKER_BIN="$(command -v docker)"

"${DOCKER[@]}" pull "$IMAGE"
"${DOCKER[@]}" rm -f "$NAME" >/dev/null 2>&1 || true
"${DOCKER[@]}" volume rm "$NAME" >/dev/null 2>&1 || true
"${DOCKER[@]}" volume create "$NAME" >/dev/null
"${DOCKER[@]}" run -d --name "$NAME" \
  -p 18083:8080 -p 50001:50000 \
  -e JAVA_OPTS="-Djenkins.install.runSetupWizard=false -Dhudson.plugins.git.GitSCM.ALLOW_LOCAL_CHECKOUT=true" \
  -v "$NAME":/var/jenkins_home \
  -v "$ROOT":/repo:ro \
  -v /var/run/docker.sock:/var/run/docker.sock \
  --group-add "$DOCKER_GID" \
  "$IMAGE"

for _ in $(seq 1 60); do
  curl -fsS http://127.0.0.1:18083/login >/dev/null 2>&1 && break
  sleep 2
done

"${DOCKER[@]}" cp "$HOST_DOCKER_BIN" "$NAME":/usr/bin/docker
"${DOCKER[@]}" exec -u root "$NAME" bash -lc 'chmod 755 /usr/bin/docker; ls -l /usr/bin/docker /var/run/docker.sock; /usr/bin/docker version'

"${DOCKER[@]}" exec -u root "$NAME" bash -lc \
  'export PATH=/opt/java/openjdk/bin:$PATH; jenkins-plugin-cli --plugins workflow-aggregator git junit timestamper'
"${DOCKER[@]}" restart "$NAME"
for _ in $(seq 1 60); do
  curl -fsS http://127.0.0.1:18083/login >/dev/null 2>&1 && break
  sleep 2
done

# restart 后确认 docker CLI 仍在；镜像层可写，一般会保留。
if ! "${DOCKER[@]}" exec "$NAME" test -x /usr/bin/docker; then
  "${DOCKER[@]}" cp "$HOST_DOCKER_BIN" "$NAME":/usr/bin/docker
  "${DOCKER[@]}" exec -u root "$NAME" chmod 755 /usr/bin/docker
fi

{
  echo "===== jenkins container docker ====="
  "${DOCKER[@]}" exec "$NAME" bash -lc 'ls -l /usr/bin/docker /var/run/docker.sock; id; /usr/bin/docker version'
} | tee "$EVIDENCE/jenkins-image-docker-in-container.txt"

python3 - "$ROOT" "$BRANCH" <<'PY'
import pathlib, sys
root, branch = sys.argv[1], sys.argv[2]
xml = f"""<?xml version='1.1' encoding='UTF-8'?>
<flow-definition plugin="workflow-job">
  <description>跑现有 labs/java-cicd/ci/Jenkinsfile，含 Image 阶段</description>
  <keepDependencies>false</keepDependencies>
  <definition class="org.jenkinsci.plugins.workflow.cps.CpsScmFlowDefinition" plugin="workflow-cps">
    <scm class="hudson.plugins.git.GitSCM" plugin="git">
      <configVersion>2</configVersion>
      <userRemoteConfigs>
        <hudson.plugins.git.UserRemoteConfig>
          <url>file:///repo</url>
        </hudson.plugins.git.UserRemoteConfig>
      </userRemoteConfigs>
      <branches>
        <hudson.plugins.git.BranchSpec>
          <name>*/{branch}</name>
        </hudson.plugins.git.BranchSpec>
      </branches>
      <doGenerateSubmoduleConfigurations>false</doGenerateSubmoduleConfigurations>
      <submoduleCfg class="empty-list"/>
      <extensions/>
    </scm>
    <scriptPath>labs/java-cicd/ci/Jenkinsfile</scriptPath>
    <lightweight>true</lightweight>
  </definition>
  <triggers/>
  <disabled>false</disabled>
</flow-definition>
"""
pathlib.Path("/tmp/jenkins-job-image.xml").write_text(xml)
PY

rm -f /tmp/jenkins-image.cookies
crumb_json=$(curl -sS -c /tmp/jenkins-image.cookies -b /tmp/jenkins-image.cookies http://127.0.0.1:18083/crumbIssuer/api/json)
crumb=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["crumb"])' <<<"$crumb_json")
field=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["crumbRequestField"])' <<<"$crumb_json")

if ! curl -fsS http://127.0.0.1:18083/job/$JOB/api/json >/dev/null 2>&1; then
  curl -sS -c /tmp/jenkins-image.cookies -b /tmp/jenkins-image.cookies -X POST \
    -H "$field: $crumb" -H 'Content-Type: application/xml' \
    --data-binary @/tmp/jenkins-job-image.xml \
    "http://127.0.0.1:18083/createItem?name=$JOB" >/dev/null
fi

crumb_json=$(curl -sS -c /tmp/jenkins-image.cookies -b /tmp/jenkins-image.cookies http://127.0.0.1:18083/crumbIssuer/api/json)
crumb=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["crumb"])' <<<"$crumb_json")
field=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["crumbRequestField"])' <<<"$crumb_json")
curl -sS -c /tmp/jenkins-image.cookies -b /tmp/jenkins-image.cookies -X POST -H "$field: $crumb" \
  "http://127.0.0.1:18083/job/$JOB/build" >/dev/null

for _ in $(seq 1 150); do
  info=$(curl -sS "http://127.0.0.1:18083/job/$JOB/lastBuild/api/json" || true)
  echo "$info" | grep -q '"building":false' && break
  sleep 4
done

curl -sS "http://127.0.0.1:18083/job/$JOB/lastBuild/consoleText" | tee "$EVIDENCE/jenkins-image-console.txt" | tail -40
curl -sS "http://127.0.0.1:18083/job/$JOB/lastBuild/api/json" | tee "$EVIDENCE/jenkins-image-build-api.json"
echo
curl -sS "http://127.0.0.1:18083/job/$JOB/lastBuild/testReport/api/json" | tee "$EVIDENCE/jenkins-image-test-report.json" >/dev/null || true

GIT_SHA="$(git -C "$ROOT" rev-parse HEAD)"
{
  echo "===== host images matching cicd-demo ====="
  "${DOCKER[@]}" images --format '{{.Repository}}:{{.Tag}} {{.ID}} {{.CreatedSince}}' | grep cicd-demo || true
  echo "===== inspect cicd-demo:${GIT_SHA} ====="
  "${DOCKER[@]}" image inspect "cicd-demo:${GIT_SHA}" --format 'id={{.Id}} tags={{json .RepoTags}} created={{.Created}}' || echo "missing cicd-demo:${GIT_SHA}"
} | tee "$EVIDENCE/jenkins-image-host-images.txt"

echo "Jenkins: http://127.0.0.1:18083/job/$JOB/"
