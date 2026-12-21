#!/usr/bin/env bash
# 本地 kind 上部署 cicd-demo，演示滚动发布与回滚，并记录探针与副本状态。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
LAB="$ROOT/labs/k8s-jenkins"
EVIDENCE="$LAB/evidence/verified"
NS=k8s-jenkins-lab
APP_DIR="$ROOT/labs/java-cicd/app"
ORIG_YAML="$ROOT/labs/java-cicd/deploy/k8s-rolling.yaml"
CLUSTER="${KIND_CLUSTER_NAME:-k8s-jenkins-lab}"
TOKEN="${APP_API_TOKEN:-k8s-lab-demo-token}"
PF_PORT="${PF_PORT:-18080}"

mkdir -p "$EVIDENCE"
need() { command -v "$1" >/dev/null 2>&1 || { echo "缺少命令: $1" >&2; exit 1; }; }
need kubectl
need curl
need docker

DOCKER=(docker)
if ! docker info >/dev/null 2>&1; then
  DOCKER=(sudo docker)
fi
KIND=(kind)
if ! kind get clusters >/dev/null 2>&1; then
  KIND=(sudo kind)
fi

log() { echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] $*" | tee -a "$EVIDENCE/demo-timeline.txt"; }

snapshot() {
  local name="$1"
  {
    echo "===== $name ====="
    echo "--- deploy ---"
    kubectl -n "$NS" get deploy,rs,po -o wide
    echo "--- probes ---"
    kubectl -n "$NS" get deploy cicd-demo -o jsonpath='{range .spec.template.spec.containers[0]}startup={.startupProbe.httpGet.path} liveness={.livenessProbe.httpGet.path} readiness={.readinessProbe.httpGet.path}{"\n"}{end}'
    echo "--- replica status ---"
    kubectl -n "$NS" get deploy cicd-demo -o jsonpath='replicas={.status.replicas} ready={.status.readyReplicas} updated={.status.updatedReplicas} available={.status.availableReplicas} unavailable={.status.unavailableReplicas}{"\n"}'
    echo "--- pod conditions ---"
    kubectl -n "$NS" get po -l app=cicd-demo -o custom-columns='NAME:.metadata.name,READY:.status.containerStatuses[0].ready,STATUS:.status.phase,RESTARTS:.status.containerStatuses[0].restartCount,IMAGE:.spec.containers[0].image,RELEASE:.metadata.labels.release'
    echo "--- rollout history ---"
    kubectl -n "$NS" rollout history deploy/cicd-demo || true
  } | tee "$EVIDENCE/${name}.txt"
}

probe_http() {
  local name="$1"
  local pf_pid=""
  kubectl -n "$NS" port-forward "svc/cicd-demo" "${PF_PORT}:80" >/tmp/k8s-jenkins-pf.log 2>&1 &
  pf_pid=$!
  local ok=0
  for _ in $(seq 1 30); do
    if curl -fsS "http://127.0.0.1:${PF_PORT}/actuator/health/readiness" >/dev/null 2>&1; then
      ok=1
      break
    fi
    sleep 1
  done
  {
    echo "===== $name ====="
    echo "port-forward pid=$pf_pid ok=$ok"
    echo "--- liveness ---"
    curl -sS -D - "http://127.0.0.1:${PF_PORT}/actuator/health/liveness" || true
    echo
    echo "--- readiness ---"
    curl -sS -D - "http://127.0.0.1:${PF_PORT}/actuator/health/readiness" || true
    echo
    echo "--- version ---"
    curl -sS -D - "http://127.0.0.1:${PF_PORT}/api/version" || true
    echo
  } | tee "$EVIDENCE/${name}.txt"
  kill "$pf_pid" >/dev/null 2>&1 || true
  wait "$pf_pid" >/dev/null 2>&1 || true
}

: > "$EVIDENCE/demo-timeline.txt"
log "开始滚动发布演示 cluster=$CLUSTER"

if ! kubectl get nodes >/dev/null 2>&1; then
  echo "kubectl 无法连接集群" >&2
  exit 1
fi
kubectl get nodes -o wide | tee "$EVIDENCE/00-nodes.txt"

if ! "${DOCKER[@]}" image inspect cicd-demo:k8s-v1 >/dev/null 2>&1; then
  log "构建 cicd-demo:k8s-v1"
  "${DOCKER[@]}" build -t cicd-demo:k8s-v1 "$APP_DIR"
fi
"${DOCKER[@]}" tag cicd-demo:k8s-v1 cicd-demo:k8s-v2
log "把本地镜像装入 kind"
"${KIND[@]}" load docker-image cicd-demo:k8s-v1 cicd-demo:k8s-v2 --name "$CLUSTER"

kubectl apply -f "$LAB/deploy/namespace.yaml"
kubectl -n "$NS" create secret generic cicd-demo-secret \
  --from-literal=api-token="$TOKEN" \
  --dry-run=client -o yaml | kubectl apply -f -

# 先按原教学清单做一次可执行替换，证明原文件字段能落到集群。
TMP_ORIG="$(mktemp)"
sed -e "s/REPLACE_WITH_GIT_SHA/k8s-v1/g" \
    -e "s/image: cicd-demo:k8s-v1/image: cicd-demo:k8s-v1\\n          imagePullPolicy: IfNotPresent/" \
    "$ORIG_YAML" > "$TMP_ORIG"
# 原清单没有 namespace，也没有 APP_VERSION；这里只验证原滚动字段能 apply。
# 为避免和后续独立命名空间冲突，原清单验证放到 default 以外会改名，故仅 dry-run + 记录。
kubectl apply --dry-run=server -f "$TMP_ORIG" | tee "$EVIDENCE/01-original-yaml-dry-run.txt"
rm -f "$TMP_ORIG"

log "部署 v1"
kubectl apply -f "$LAB/deploy/k8s-rolling-v1.yaml"
kubectl -n "$NS" rollout status deploy/cicd-demo --timeout=180s
snapshot "02-v1-ready"
probe_http "03-v1-probes"

log "开始滚动到 v2"
kubectl apply -f "$LAB/deploy/k8s-rolling-v2.yaml"
# 滚动窗口采样：maxSurge=1 时应短暂看到 4 个 Pod，且新旧镜像并存。
for i in 1 2 3 4 5 6 7 8 9 10; do
  {
    echo "----- rolling sample $i -----"
    kubectl -n "$NS" get deploy cicd-demo -o jsonpath='ready={.status.readyReplicas} updated={.status.updatedReplicas} available={.status.availableReplicas}{"\n"}'
    kubectl -n "$NS" get po -l app=cicd-demo -o custom-columns='NAME:.metadata.name,READY:.status.containerStatuses[0].ready,IMAGE:.spec.containers[0].image,RELEASE:.metadata.labels.release'
  } | tee -a "$EVIDENCE/04-rolling-window.txt"
  if kubectl -n "$NS" rollout status deploy/cicd-demo --timeout=3s >/dev/null 2>&1; then
    break
  fi
  sleep 2
done
kubectl -n "$NS" rollout status deploy/cicd-demo --timeout=180s
snapshot "05-v2-ready"
probe_http "06-v2-probes"

log "回滚到上一修订"
kubectl -n "$NS" rollout undo deploy/cicd-demo
kubectl -n "$NS" rollout status deploy/cicd-demo --timeout=180s
snapshot "07-rollback-ready"
probe_http "08-rollback-probes"

log "演示结束"
echo "证据目录: $EVIDENCE"
