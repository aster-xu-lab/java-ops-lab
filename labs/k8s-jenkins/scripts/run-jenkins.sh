#!/usr/bin/env bash
# 启动本地 Jenkins，安装跑现有 Jenkinsfile 所需插件，并执行该流水线。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
EVIDENCE="$ROOT/labs/k8s-jenkins/evidence/verified"
JOB=java-cicd-existing
IMAGE=jenkins/jenkins:lts-jdk21
NAME=jenkins-k8s-lab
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

"${DOCKER[@]}" pull "$IMAGE"
"${DOCKER[@]}" rm -f "$NAME" >/dev/null 2>&1 || true
"${DOCKER[@]}" volume create "$NAME" >/dev/null
"${DOCKER[@]}" run -d --name "$NAME" \
  -p 18081:8080 -p 50000:50000 \
  -e JAVA_OPTS="-Djenkins.install.runSetupWizard=false -Dhudson.plugins.git.GitSCM.ALLOW_LOCAL_CHECKOUT=true" \
  -v "$NAME":/var/jenkins_home \
  -v "$ROOT":/repo:ro \
  "$IMAGE"

for _ in $(seq 1 60); do
  curl -fsS http://127.0.0.1:18081/login >/dev/null 2>&1 && break
  sleep 2
done

"${DOCKER[@]}" exec -u root "$NAME" bash -lc \
  'export PATH=/opt/java/openjdk/bin:$PATH; jenkins-plugin-cli --plugins workflow-aggregator git junit timestamper'
"${DOCKER[@]}" restart "$NAME"
for _ in $(seq 1 60); do
  curl -fsS http://127.0.0.1:18081/login >/dev/null 2>&1 && break
  sleep 2
done

python3 - "$ROOT" "$BRANCH" <<'PY'
import pathlib, sys
root, branch = sys.argv[1], sys.argv[2]
xml = f"""<?xml version='1.1' encoding='UTF-8'?>
<flow-definition plugin="workflow-job">
  <description>跑现有 labs/java-cicd/ci/Jenkinsfile</description>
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
pathlib.Path("/tmp/jenkins-job-existing.xml").write_text(xml)
PY

rm -f /tmp/jenkins.cookies
crumb_json=$(curl -sS -c /tmp/jenkins.cookies -b /tmp/jenkins.cookies http://127.0.0.1:18081/crumbIssuer/api/json)
crumb=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["crumb"])' <<<"$crumb_json")
field=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["crumbRequestField"])' <<<"$crumb_json")

if ! curl -fsS http://127.0.0.1:18081/job/$JOB/api/json >/dev/null 2>&1; then
  curl -sS -c /tmp/jenkins.cookies -b /tmp/jenkins.cookies -X POST \
    -H "$field: $crumb" -H 'Content-Type: application/xml' \
    --data-binary @/tmp/jenkins-job-existing.xml \
    "http://127.0.0.1:18081/createItem?name=$JOB" >/dev/null
fi

crumb_json=$(curl -sS -c /tmp/jenkins.cookies -b /tmp/jenkins.cookies http://127.0.0.1:18081/crumbIssuer/api/json)
crumb=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["crumb"])' <<<"$crumb_json")
field=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["crumbRequestField"])' <<<"$crumb_json")
curl -sS -c /tmp/jenkins.cookies -b /tmp/jenkins.cookies -X POST -H "$field: $crumb" \
  "http://127.0.0.1:18081/job/$JOB/build" >/dev/null

for _ in $(seq 1 90); do
  info=$(curl -sS "http://127.0.0.1:18081/job/$JOB/lastBuild/api/json" || true)
  echo "$info" | grep -q '"building":false' && break
  sleep 4
done

curl -sS "http://127.0.0.1:18081/job/$JOB/lastBuild/consoleText" | tee "$EVIDENCE/jenkins-rerun-console.txt" | tail -30
curl -sS "http://127.0.0.1:18081/job/$JOB/lastBuild/api/json"
echo
echo "Jenkins: http://127.0.0.1:18081/job/$JOB/"
