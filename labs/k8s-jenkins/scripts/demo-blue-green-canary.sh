#!/usr/bin/env bash
# 在独立命名空间落地蓝绿与金丝雀，记录副本与 /api/version 流量落点。
# 不改 labs/k8s-jenkins 滚动清单，也不动命名空间 k8s-jenkins-lab。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
LAB="$ROOT/labs/k8s-jenkins"
EVIDENCE="$LAB/evidence/verified-bg-canary"
NS=k8s-bg-canary-lab
APP_DIR="$ROOT/labs/java-cicd/app"
ORIG_BG="$ROOT/labs/java-cicd/deploy/k8s-blue-green.yaml"
ORIG_CANARY="$ROOT/labs/java-cicd/deploy/k8s-canary.yaml"
CLUSTER="${KIND_CLUSTER_NAME:-k8s-jenkins-lab}"
TOKEN="${APP_API_TOKEN:-k8s-lab-demo-token}"
PF_PORT="${PF_PORT:-18082}"
SAMPLE_N="${SAMPLE_N:-100}"

mkdir -p "$EVIDENCE"
need() { command -v "$1" >/dev/null 2>&1 || { echo "缺少命令: $1" >&2; exit 1; }; }
need kubectl
need curl
need python3

DOCKER=(docker)
if ! docker info >/dev/null 2>&1; then
  DOCKER=(sudo docker)
fi
KIND=(kind)
if ! kind get clusters >/dev/null 2>&1; then
  KIND=(sudo kind)
fi

log() { echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] $*" | tee -a "$EVIDENCE/demo-timeline.txt"; }

wait_pf() {
  local svc="$1"
  local pf_pid=""
  kubectl -n "$NS" port-forward "svc/${svc}" "${PF_PORT}:80" >/tmp/k8s-bg-canary-pf.log 2>&1 &
  pf_pid=$!
  local ok=0
  for _ in $(seq 1 40); do
    if curl -fsS "http://127.0.0.1:${PF_PORT}/actuator/health/readiness" >/dev/null 2>&1; then
      ok=1
      break
    fi
    sleep 1
  done
  echo "$pf_pid $ok"
}

stop_pf() {
  local pf_pid="$1"
  kill "$pf_pid" >/dev/null 2>&1 || true
  wait "$pf_pid" >/dev/null 2>&1 || true
}

probe_http() {
  local name="$1"
  local svc="${2:-cicd-demo}"
  read -r pf_pid ok <<<"$(wait_pf "$svc")"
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
  stop_pf "$pf_pid"
}

sample_versions() {
  local name="$1"
  local svc="${2:-cicd-demo}"
  # 本环境 kube-proxy 因内核缺少 xt_statistic 无法编程 ClusterIP。
  # kubectl port-forward svc 又会固定到单个 Pod。
  # 因此从 Ready Pod 直连当前 Service 的 Ready endpoint IP，记录流量落点。
  local pod=""
  pod=$(kubectl -n "$NS" get po --field-selector=status.phase=Running -o json | python3 -c 'import json,sys; items=json.load(sys.stdin)["items"];
print(next((i["metadata"]["name"] for i in items if not i["metadata"].get("deletionTimestamp") and i.get("status",{}).get("containerStatuses") and i["status"]["containerStatuses"][0].get("ready")), ""))')
  local endpoints=""
  endpoints=$(kubectl -n "$NS" get endpoints "$svc" -o jsonpath='{range .subsets[*].addresses[*]}{.ip}{"\n"}{end}' | tr '\n' ' ')
  {
    echo "===== $name ====="
    echo "method=direct-ready-endpoint-ip"
    echo "note=ClusterIP unavailable; not kube-proxy load balancing"
    echo "clientPod=${pod:-none} samples=$SAMPLE_N"
    echo "endpoints=${endpoints:-none}"
    if [[ -z "$pod" || -z "${endpoints// }" ]]; then
      echo "ERROR missing client pod or ready endpoints"
    else
      kubectl -n "$NS" exec "$pod" -- sh -c "
        set -- ${endpoints}
        n=\$#
        i=1
        while [ \$i -le ${SAMPLE_N} ]; do
          idx=\$(( (i - 1) % n + 1 ))
          eval ip=\\\${\$idx}
          printf '%s ' \"\$i\"
          curl -sS -m 3 http://\$ip:8080/api/version || printf 'ERROR'
          echo
          i=\$((i+1))
        done
      "
    fi
  } | tee "$EVIDENCE/${name}.raw.txt" >/dev/null
  python3 - "$name" "$EVIDENCE/${name}.raw.txt" "$EVIDENCE/${name}.txt" <<'PY'
import json, sys, collections, re
name, raw_path, out = sys.argv[1], sys.argv[2], sys.argv[3]
counts = collections.Counter()
rows = []
with open(raw_path, encoding="utf-8") as fh:
    raw = fh.read().splitlines()
header = [line for line in raw if not re.match(r"^\d+ ", line)]
for line in raw:
    m = re.match(r"^(\d+) (.*)$", line)
    if not m:
        continue
    idx, body = m.group(1), m.group(2)
    try:
        data = json.loads(body)
        key = f"{data.get('version')}|{data.get('gitSha')}"
        counts[key] += 1
        rows.append(f"{idx} version={data.get('version')} gitSha={data.get('gitSha')}")
    except Exception:
        counts["ERROR"] += 1
        rows.append(f"{idx} ERROR {body}")
lines = header + rows + ["--- counts ---"]
for key, value in sorted(counts.items()):
    lines.append(f"{key} {value}")
text = "\n".join(lines) + "\n"
open(out, "w", encoding="utf-8").write(text)
print(text, end="")
PY
  rm -f "$EVIDENCE/${name}.raw.txt"
}

snapshot() {
  local name="$1"
  {
    echo "===== $name ====="
    echo "--- deploy ---"
    kubectl -n "$NS" get deploy,rs,po,svc,endpoints -o wide
    echo "--- replica status ---"
    kubectl -n "$NS" get deploy -o custom-columns='NAME:.metadata.name,DESIRED:.spec.replicas,READY:.status.readyReplicas,AVAILABLE:.status.availableReplicas,UPDATED:.status.updatedReplicas'
    echo "--- pod labels ---"
    kubectl -n "$NS" get po -o custom-columns='NAME:.metadata.name,READY:.status.containerStatuses[0].ready,STATUS:.status.phase,IMAGE:.spec.containers[0].image,COLOR:.metadata.labels.color,TRACK:.metadata.labels.track'
    echo "--- service selector ---"
    kubectl -n "$NS" get svc cicd-demo -o jsonpath='selector={.spec.selector}{"\n"}' || true
    echo "--- endpoints ---"
    kubectl -n "$NS" get endpoints cicd-demo -o yaml || true
  } | tee "$EVIDENCE/${name}.txt"
}

ensure_secret() {
  kubectl -n "$NS" create secret generic cicd-demo-secret \
    --from-literal=api-token="$TOKEN" \
    --dry-run=client -o yaml | kubectl apply -f -
}

# 原清单拉镜像失败时，Pod 可能卡在 ContainerCreating，普通 delete ns 会超时。
cleanup_ns() {
  local ns="$1"
  kubectl delete deploy,svc,po -n "$ns" --all --wait=false >/dev/null 2>&1 || true
  kubectl delete po -n "$ns" --all --grace-period=0 --force --wait=false >/dev/null 2>&1 || true
  kubectl delete ns "$ns" --wait=false >/dev/null 2>&1 || true
  for _ in $(seq 1 36); do
    if ! kubectl get ns "$ns" >/dev/null 2>&1; then
      return 0
    fi
    kubectl delete po -n "$ns" --all --grace-period=0 --force --wait=false >/dev/null 2>&1 || true
    sleep 5
  done
  echo "命名空间 $ns 仍未删除" >&2
  kubectl get ns "$ns" -o yaml >&2 || true
  return 1
}

: > "$EVIDENCE/demo-timeline.txt"
log "开始蓝绿与金丝雀演示 cluster=$CLUSTER ns=$NS"

if ! kubectl get nodes >/dev/null 2>&1; then
  echo "kubectl 无法连接集群" >&2
  exit 1
fi
kubectl get nodes -o wide | tee "$EVIDENCE/00-nodes.txt"
{
  echo "===== kube-proxy / ClusterIP 限制 ====="
  kubectl -n kube-system get po -l k8s-app=kube-proxy -o wide
  echo "--- kube-proxy logs ---"
  kubectl -n kube-system logs ds/kube-proxy --tail=20 || true
  echo "--- statistic match ---"
  sudo docker exec "${CLUSTER}-control-plane" iptables-nft -N TESTSTAT >/dev/null 2>&1 || true
  sudo docker exec "${CLUSTER}-control-plane" iptables-nft -A TESTSTAT -m statistic --mode random --probability 0.5 -j RETURN 2>&1 || true
  sudo docker exec "${CLUSTER}-control-plane" iptables-nft -F TESTSTAT >/dev/null 2>&1 || true
  sudo docker exec "${CLUSTER}-control-plane" iptables-nft -X TESTSTAT >/dev/null 2>&1 || true
} | tee "$EVIDENCE/00b-kube-proxy-limit.txt"

# 原清单 as-is：此时节点上还没有 BLUE_SHA 等同名本地标签，预期拉镜像失败。
ORIG_NS=k8s-bg-canary-orig
cleanup_ns "$ORIG_NS" || true
kubectl create ns "$ORIG_NS"
log "原蓝绿清单 as-is apply"
kubectl -n "$ORIG_NS" apply -f "$ORIG_BG" | tee "$EVIDENCE/01-original-blue-green-apply.txt"
sleep 35
{
  echo "===== original blue-green as-is ====="
  kubectl -n "$ORIG_NS" get deploy,po,svc
  echo "--- describe first blue pod ---"
  BLUE_POD=$(kubectl -n "$ORIG_NS" get po -l color=blue -o jsonpath='{.items[0].metadata.name}' || true)
  if [[ -n "${BLUE_POD}" ]]; then
    kubectl -n "$ORIG_NS" describe po "$BLUE_POD" | sed -n '1,80p'
  fi
} | tee "$EVIDENCE/02-original-blue-green-asis.txt"

log "原金丝雀清单 as-is apply"
cleanup_ns "$ORIG_NS"
kubectl create ns "$ORIG_NS"
kubectl -n "$ORIG_NS" apply -f "$ORIG_CANARY" | tee "$EVIDENCE/03-original-canary-apply.txt"
sleep 35
{
  echo "===== original canary as-is ====="
  kubectl -n "$ORIG_NS" get deploy,po,svc
  echo "--- describe first stable pod ---"
  STABLE_POD=$(kubectl -n "$ORIG_NS" get po -l track=stable -o jsonpath='{.items[0].metadata.name}' || true)
  if [[ -n "${STABLE_POD}" ]]; then
    kubectl -n "$ORIG_NS" describe po "$STABLE_POD" | sed -n '1,80p'
  fi
} | tee "$EVIDENCE/04-original-canary-asis.txt"
cleanup_ns "$ORIG_NS"

if ! "${DOCKER[@]}" image inspect cicd-demo:k8s-blue >/dev/null 2>&1; then
  log "构建 cicd-demo:k8s-blue"
  "${DOCKER[@]}" build -t cicd-demo:k8s-blue "$APP_DIR"
fi
"${DOCKER[@]}" tag cicd-demo:k8s-blue cicd-demo:k8s-green
"${DOCKER[@]}" tag cicd-demo:k8s-blue cicd-demo:k8s-stable
"${DOCKER[@]}" tag cicd-demo:k8s-blue cicd-demo:k8s-canary
"${DOCKER[@]}" tag cicd-demo:k8s-blue cicd-demo:BLUE_SHA
"${DOCKER[@]}" tag cicd-demo:k8s-blue cicd-demo:GREEN_SHA
"${DOCKER[@]}" tag cicd-demo:k8s-blue cicd-demo:STABLE_SHA
"${DOCKER[@]}" tag cicd-demo:k8s-blue cicd-demo:CANARY_SHA
log "把本地镜像装入 kind"
"${KIND[@]}" load docker-image \
  cicd-demo:k8s-blue cicd-demo:k8s-green \
  cicd-demo:k8s-stable cicd-demo:k8s-canary \
  cicd-demo:BLUE_SHA cicd-demo:GREEN_SHA \
  cicd-demo:STABLE_SHA cicd-demo:CANARY_SHA \
  --name "$CLUSTER"

log "原蓝绿清单在 kind load 同名标签后再 apply"
kubectl create ns "$ORIG_NS"
kubectl -n "$ORIG_NS" apply -f "$ORIG_BG" | tee "$EVIDENCE/05-original-blue-green-loaded-apply.txt"
# 原清单没有 Token。镜像默认 prod，预期 Pod Running 但 Ready=false。
sleep 40
{
  echo "===== original blue-green after kind load ====="
  kubectl -n "$ORIG_NS" get deploy,po,svc
  echo "--- service selector ---"
  kubectl -n "$ORIG_NS" get svc cicd-demo -o jsonpath='selector={.spec.selector}{"\n"}'
  echo "--- endpoints ---"
  kubectl -n "$ORIG_NS" get endpoints cicd-demo -o yaml
  BLUE_POD=$(kubectl -n "$ORIG_NS" get po -l color=blue -o jsonpath='{.items[0].metadata.name}' || true)
  GREEN_POD=$(kubectl -n "$ORIG_NS" get po -l color=green -o jsonpath='{.items[0].metadata.name}' || true)
  echo "--- blue describe events ---"
  kubectl -n "$ORIG_NS" describe po "$BLUE_POD" | sed -n '/Events:/,$p'
  echo "--- blue in-pod readiness/version ---"
  kubectl -n "$ORIG_NS" exec "$BLUE_POD" -- curl -sS -D - http://127.0.0.1:8080/actuator/health/readiness || true
  echo
  kubectl -n "$ORIG_NS" exec "$BLUE_POD" -- curl -sS http://127.0.0.1:8080/api/version || true
  echo
  echo "--- green in-pod version ---"
  kubectl -n "$ORIG_NS" exec "$GREEN_POD" -- curl -sS http://127.0.0.1:8080/api/version || true
  echo
} | tee "$EVIDENCE/06-original-blue-green-loaded.txt"
NS_SAVE="$NS"
NS="$ORIG_NS"
probe_http "07-original-blue-green-service-probe"

log "原金丝雀清单在 kind load 同名标签后再 apply"
cleanup_ns "$ORIG_NS"
kubectl create ns "$ORIG_NS"
kubectl -n "$ORIG_NS" apply -f "$ORIG_CANARY" | tee "$EVIDENCE/08-original-canary-loaded-apply.txt"
sleep 40
{
  echo "===== original canary after kind load ====="
  kubectl -n "$ORIG_NS" get deploy,po,svc
  echo "--- replica ---"
  kubectl -n "$ORIG_NS" get deploy -o custom-columns='NAME:.metadata.name,DESIRED:.spec.replicas,READY:.status.readyReplicas'
  echo "--- endpoints ---"
  kubectl -n "$ORIG_NS" get endpoints cicd-demo -o yaml
  STABLE_POD=$(kubectl -n "$ORIG_NS" get po -l track=stable -o jsonpath='{.items[0].metadata.name}' || true)
  CANARY_POD=$(kubectl -n "$ORIG_NS" get po -l track=canary -o jsonpath='{.items[0].metadata.name}' || true)
  echo "--- stable in-pod readiness/version ---"
  kubectl -n "$ORIG_NS" exec "$STABLE_POD" -- curl -sS -D - http://127.0.0.1:8080/actuator/health/readiness || true
  echo
  kubectl -n "$ORIG_NS" exec "$STABLE_POD" -- curl -sS http://127.0.0.1:8080/api/version || true
  echo
  echo "--- canary in-pod version ---"
  kubectl -n "$ORIG_NS" exec "$CANARY_POD" -- curl -sS http://127.0.0.1:8080/api/version || true
  echo
} | tee "$EVIDENCE/09-original-canary-loaded.txt"
NS="$ORIG_NS"
probe_http "10-original-canary-service-probe"
NS="$NS_SAVE"
cleanup_ns "$ORIG_NS"

# 可执行副本：独立命名空间，不碰滚动实验的 k8s-jenkins-lab。
kubectl apply -f "$LAB/deploy/namespace-bg-canary.yaml"
ensure_secret

log "部署可执行蓝绿，Service 指向 blue"
kubectl -n "$NS" delete deploy,svc --all --wait=true --timeout=180s >/dev/null 2>&1 || true
kubectl apply -f "$LAB/deploy/k8s-blue-green.yaml"
kubectl -n "$NS" rollout status deploy/cicd-demo-blue --timeout=180s
kubectl -n "$NS" rollout status deploy/cicd-demo-green --timeout=180s
snapshot "13-bg-both-colors-ready"
probe_http "14-bg-blue-probes"
sample_versions "15-bg-blue-traffic"

log "蓝绿切流到 green"
kubectl -n "$NS" patch svc cicd-demo --type merge -p '{"spec":{"selector":{"app":"cicd-demo","color":"green"}}}'
sleep 3
snapshot "16-bg-switched-green"
probe_http "17-bg-green-probes"
sample_versions "18-bg-green-traffic"

log "蓝绿回滚：selector 切回 blue"
kubectl -n "$NS" patch svc cicd-demo --type merge -p '{"spec":{"selector":{"app":"cicd-demo","color":"blue"}}}'
sleep 3
snapshot "19-bg-rollback-blue"
probe_http "20-bg-rollback-probes"
sample_versions "21-bg-rollback-traffic"

log "清理蓝绿对象，准备金丝雀"
kubectl -n "$NS" delete deploy cicd-demo-blue cicd-demo-green --wait=true --timeout=180s
kubectl -n "$NS" delete svc cicd-demo --wait=true --timeout=60s

log "部署可执行金丝雀 9:1"
kubectl apply -f "$LAB/deploy/k8s-canary.yaml"
kubectl -n "$NS" rollout status deploy/cicd-demo-stable --timeout=240s
kubectl -n "$NS" rollout status deploy/cicd-demo-canary --timeout=180s
snapshot "22-canary-ready"
probe_http "23-canary-probes"
sample_versions "24-canary-traffic"

log "金丝雀回滚：canary replicas=0"
kubectl -n "$NS" scale deploy/cicd-demo-canary --replicas=0
kubectl -n "$NS" rollout status deploy/cicd-demo-canary --timeout=120s
for _ in $(seq 1 30); do
  left=$(kubectl -n "$NS" get po -l track=canary --no-headers 2>/dev/null | wc -l | tr -d ' ')
  [[ "$left" == "0" ]] && break
  sleep 2
done
snapshot "25-canary-rollback"
sample_versions "26-canary-rollback-traffic"

log "演示结束，保留命名空间 $NS 便于复查；滚动命名空间 k8s-jenkins-lab 未改"
echo "证据目录: $EVIDENCE"
