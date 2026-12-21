#!/usr/bin/env bash
# 安装并启动本实验需要的本地依赖：Docker、kind、kubectl。
# 本环境没有 systemd，dockerd 需手工拉起。
set -euo pipefail

CLUSTER="${KIND_CLUSTER_NAME:-k8s-jenkins-lab}"

if ! command -v docker >/dev/null 2>&1; then
  sudo apt-get update -qq
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq docker.io iptables curl ca-certificates conntrack
fi

if ! docker info >/dev/null 2>&1 && ! sudo docker info >/dev/null 2>&1; then
  sudo dockerd >/tmp/dockerd.log 2>&1 &
  for _ in $(seq 1 30); do
    sudo docker info >/dev/null 2>&1 && break
    sleep 1
  done
fi

if ! command -v kubectl >/dev/null 2>&1; then
  KVER=$(curl -fsSL https://dl.k8s.io/release/stable.txt)
  curl -fsSL -o /tmp/kubectl "https://dl.k8s.io/release/${KVER}/bin/linux/amd64/kubectl"
  sudo install -m 0755 /tmp/kubectl /usr/local/bin/kubectl
fi

if ! command -v kind >/dev/null 2>&1; then
  curl -fsSL -o /tmp/kind "https://kind.sigs.k8s.io/dl/v0.27.0/kind-linux-amd64"
  sudo install -m 0755 /tmp/kind /usr/local/bin/kind
fi

KIND=(kind)
DOCKER=(docker)
if ! docker info >/dev/null 2>&1; then
  DOCKER=(sudo docker)
  KIND=(sudo kind)
fi

if ! "${KIND[@]}" get clusters | grep -qx "$CLUSTER"; then
  "${KIND[@]}" create cluster --name "$CLUSTER" --wait 120s
fi

mkdir -p "$HOME/.kube"
if [[ "${KIND[0]}" == "sudo" ]]; then
  sudo kind get kubeconfig --name "$CLUSTER" > "$HOME/.kube/config"
else
  kind get kubeconfig --name "$CLUSTER" > "$HOME/.kube/config"
fi

kubectl get nodes
echo "cluster $CLUSTER ready"
