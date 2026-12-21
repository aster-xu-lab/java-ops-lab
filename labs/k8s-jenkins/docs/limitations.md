# 限制与未验证项

日期：2026-12-21（Asia/Shanghai）

## 已做但仍有边界

- 集群是单节点 kind，不是多节点生产集群，也没有 Ingress、HPA、NetworkPolicy、PodDisruptionBudget。
- 原滚动清单只做了替换占位符后的 server dry-run，真正落地的是本目录可执行副本。
- `cicd-demo:k8s-v1` 与 `cicd-demo:k8s-v2` 指向同一镜像 ID。版本差异靠运行时环境变量，不是两份不同 JAR。
- 回滚用了 `kubectl rollout undo`。当时出现提示：资源先前由 `kubectl apply` 管理，undo 不会改 `last-applied-configuration`。
- Jenkins 跑在 Docker 容器里，使用本地 `file:///repo` 检出，并打开了 `ALLOW_LOCAL_CHECKOUT`。这不是带鉴权的多用户 Jenkins，也没有 Jenkins agent 集群。
- Jenkins 的 Image 阶段被跳过，因为容器内没有 `/usr/bin/docker`。镜像构建是在宿主机 Docker 上完成的。
- 本环境没有 systemd，`dockerd` 是手工拉起的。

## 未验证

- k3s、minikube
- 原蓝绿清单 `labs/java-cicd/deploy/k8s-blue-green.yaml`
- 原金丝雀清单 `labs/java-cicd/deploy/k8s-canary.yaml`
- 把原滚动清单不加修改地直接 apply（原文含 `REPLACE_WITH_GIT_SHA`）
- 就绪失败时滚动中断、探针配错导致的发布卡住
- Jenkins 在真实 Git 远程、凭据、多分支流水线上的运行
- Jenkins 容器内构建并推送镜像
- 本目录 `ci/Jenkinsfile` 最小对照稿（本次跑通的是原 Jenkinsfile）
- 生产发布审批、制品库、配置中心

## 简历口径

可以写：在本地 kind 上部署 Java 服务，按 `maxUnavailable=0` / `maxSurge=1` 做了滚动发布和 `rollout undo` 回滚，并记录探针与副本；本地 Jenkins 跑通现有 Jenkinsfile 的 Maven verify。

不要写：生产 Kubernetes 集群治理、完整 Jenkins 共享库、Jenkins 内完成镜像发布。
