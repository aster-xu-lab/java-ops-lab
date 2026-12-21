# 本地 Kubernetes 与 Jenkins 实验

把 `labs/java-cicd` 里尚未执行的滚动清单、蓝绿 / 金丝雀清单和 Jenkinsfile，尽量在本机跑通。本目录独立，不改原模块文件，也不改根 `README.md`。

对照材料：

- 原滚动清单：`labs/java-cicd/deploy/k8s-rolling.yaml`
- 原蓝绿清单：`labs/java-cicd/deploy/k8s-blue-green.yaml`
- 原金丝雀清单：`labs/java-cicd/deploy/k8s-canary.yaml`
- 原 Jenkinsfile：`labs/java-cicd/ci/Jenkinsfile`
- 示例服务：`labs/java-cicd/app`（`cicd-demo`，Actuator 探针，`/api/version`）

## 目录

| 路径 | 作用 |
|------|------|
| `deploy/k8s-rolling-v1.yaml` | 可执行滚动清单，版本 `1.0.0` / `k8s-v1` |
| `deploy/k8s-rolling-v2.yaml` | 滚动目标，版本 `1.1.0` / `k8s-v2` |
| `deploy/k8s-blue-green.yaml` | 可执行蓝绿清单，独立命名空间 |
| `deploy/k8s-canary.yaml` | 可执行金丝雀清单，9:1 副本 |
| `deploy/namespace.yaml` | 滚动实验命名空间 `k8s-jenkins-lab` |
| `deploy/namespace-bg-canary.yaml` | 蓝绿 / 金丝雀命名空间 `k8s-bg-canary-lab` |
| `scripts/setup-cluster.sh` | 安装 Docker / kind / kubectl 并创建集群 |
| `scripts/demo-rollout.sh` | 部署、滚动、回滚，并写证据 |
| `scripts/demo-blue-green-canary.sh` | apply 原清单与可执行副本，记录副本和流量落点 |
| `scripts/run-jenkins.sh` | 启动本地 Jenkins 并跑现有 Jenkinsfile（上次 Image 跳过） |
| `scripts/run-jenkins-image.sh` | 挂载 docker.sock，让原 Jenkinsfile 跑通 Image |
| `ci/Jenkinsfile` | 最小对照稿 |
| `docs/interview.md` | 面试题与参考答案 |
| `docs/limitations.md` | 限制与未验证项 |
| `docs/blue-green-canary.md` | 蓝绿、金丝雀与 Jenkins 镜像说明 |
| `evidence/verified/` | 2026-12-21 上午滚动与 Jenkins Maven 记录 |
| `evidence/verified-bg-canary/` | 2026-12-21 蓝绿、金丝雀与 Jenkins 镜像记录 |

## 本次实际环境

- 本地集群：kind `v0.27.0`，节点镜像 `kindest/node:v1.32.2`，Kubernetes `v1.32.2`
- kubectl 客户端：`v1.38.0`
- Docker：`29.1.3`，本环境无 systemd，`dockerd` 手工拉起
- Jenkins：`jenkins/jenkins:lts-jdk21`
- 未安装 k3s、minikube
- 本环境 kube-proxy 因缺少 `xt_statistic` 无法编程 ClusterIP，详见蓝绿说明

## 复现 Kubernetes 滚动与回滚

```bash
# 仓库根目录
chmod +x labs/k8s-jenkins/scripts/*.sh
./labs/k8s-jenkins/scripts/setup-cluster.sh
./labs/k8s-jenkins/scripts/demo-rollout.sh
```

脚本会：

1. 构建（或复用）`labs/java-cicd/app` 镜像，打上 `cicd-demo:k8s-v1` / `k8s-v2`
2. `kind load docker-image` 装进节点
3. 对原清单做 `REPLACE_WITH_GIT_SHA` 替换后 `kubectl apply --dry-run=server`
4. 在命名空间 `k8s-jenkins-lab` 部署 3 副本
5. 滚动到 v2，采样新旧 Pod 并存
6. `kubectl rollout undo` 回到 v1
7. 每个稳态记录探针 HTTP 与副本状态

观察命令：

```bash
kubectl -n k8s-jenkins-lab get deploy,rs,po
kubectl -n k8s-jenkins-lab rollout history deploy/cicd-demo
kubectl -n k8s-jenkins-lab port-forward svc/cicd-demo 18080:80
curl -sS http://127.0.0.1:18080/actuator/health/liveness
curl -sS http://127.0.0.1:18080/actuator/health/readiness
curl -sS http://127.0.0.1:18080/api/version
```

`prod` 配置下，就绪探针依赖 Secret `cicd-demo-secret` 的 `api-token`。脚本写入的是演示值，不是生产密钥。

2026-12-21 下午回归复跑仍然通过：v1 `3/3` 且 `version=1.0.0`，滚动窗口 `available=3`，v2 `1.1.0`，undo 后回到 `k8s-v1`。`evidence/verified/` 仍保留上午那次记录。

## 复现蓝绿与金丝雀

```bash
./labs/k8s-jenkins/scripts/demo-blue-green-canary.sh
```

说明与当次结果见 `docs/blue-green-canary.md`。

## 复现 Jenkins

只跑 Maven 门禁、沿用上次方式：

```bash
./labs/k8s-jenkins/scripts/run-jenkins.sh
```

要跑通 Image 阶段：

```bash
./labs/k8s-jenkins/scripts/run-jenkins-image.sh
```

上次跑现有 `labs/java-cicd/ci/Jenkinsfile` 时，Image 因容器内没有 `/usr/bin/docker` 被跳过。这次给 Jenkins 容器挂上宿主机 docker.sock，并放入 docker CLI 后，同一份 Jenkinsfile 执行了：

- Checkout
- `./mvnw -B verify`（8 个测试，失败 0，JaCoCo 门禁通过）
- `junit` 与 `archiveArtifacts`
- `docker build -t cicd-demo:${GIT_COMMIT} .`

Jenkins 默认拒绝 `file://` 本地检出，实验脚本设置了 `hudson.plugins.git.GitSCM.ALLOW_LOCAL_CHECKOUT=true`。`timestamps()` 需要 Timestamper 插件。

## 2026-12-21 滚动当次结果（只对上午那次运行有效）

验证时间约 10:49–10:58（Asia/Shanghai）。

| 步骤 | 结果 |
|------|------|
| kind 节点 | `k8s-jenkins-lab-control-plane` Ready，`v1.32.2` |
| 原清单 server dry-run | Deployment / Service 可通过 |
| v1 就绪 | `3/3`，三个 Pod `READY=true`，镜像 `cicd-demo:k8s-v1` |
| v1 探针 | liveness / readiness HTTP 200，`{"status":"UP"}` |
| v1 版本 | `version=1.0.0`，`gitSha=k8s-v1`，`profiles=["prod"]`，`apiTokenConfigured=true` |
| 滚动窗口 | `maxUnavailable=0`、`maxSurge=1`；采样见到 4 个 Pod，v2 先 `READY=false`，available 保持 3 |
| v2 就绪 | `3/3`，`version=1.1.0`，`gitSha=k8s-v2`，探针 UP |
| 回滚 | `rollout undo` 后回到 `cicd-demo:k8s-v1`，`version=1.0.0`，`gitSha=k8s-v1`，`3/3`，探针 UP |
| Jenkins build 1 | 失败：默认禁止本地 `file://` 检出 |
| Jenkins build 2 | 失败：缺少 Timestamper，`timestamps()` 非法 |
| Jenkins build 3 | `SUCCESS`，耗时 21298 ms；Image 阶段跳过 |

`k8s-v1` 与 `k8s-v2` 是同一镜像 ID 的两个标签。滚动能被观察到，是因为 Pod 模板里的镜像名、`APP_VERSION`、`GIT_SHA` 和 `release` 标签一起变了。

## 和原模块的关系

原 `labs/java-cicd/deploy/*.yaml` 与 `ci/Jenkinsfile` 仍保留教学原文。本目录新增可执行副本、脚本、说明和本次证据。滚动实验的清单与脚本这次没有改。
