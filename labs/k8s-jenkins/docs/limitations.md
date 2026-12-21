# 限制与未验证项

日期：2026-12-21（Asia/Shanghai）

## 已做但仍有边界

- 集群是单节点 kind，不是多节点生产集群，也没有 Ingress、HPA、NetworkPolicy、PodDisruptionBudget。
- 原滚动清单只做了替换占位符后的 server dry-run，真正落地的是本目录可执行副本。
- 原蓝绿、金丝雀清单已经 apply：as-is 拉镜像失败；load 同名标签后 Pod Running，但因 prod 缺 Token 而不 Ready。真正能切流、能区分版本的是本目录可执行副本。
- `cicd-demo` 的 `k8s-v1` / `k8s-v2` / `k8s-blue` / `k8s-green` / `k8s-stable` / `k8s-canary` 以及 Jenkins 打出的 Git SHA 标签，当次指向同一镜像 ID。版本差异靠运行时环境变量，不是两份不同 JAR。
- 回滚用了 `kubectl rollout undo`。当时出现提示：资源先前由 `kubectl apply` 管理，undo 不会改 `last-applied-configuration`。
- 本环境内核缺少 `xt_statistic`，kube-proxy 无法编程 ClusterIP。蓝绿 / 金丝雀流量记录采用直连 Ready endpoint IP，不是 Service 负载均衡实测。
- `kubectl port-forward svc/...` 会固定到单个后端 Pod，不能用来证明金丝雀分流。
- Jenkins 跑在 Docker 容器里，使用本地 `file:///repo` 检出，并打开了 `ALLOW_LOCAL_CHECKOUT`。这不是带鉴权的多用户 Jenkins，也没有 Jenkins agent 集群。
- Jenkins Image 阶段通过挂载宿主机 `docker.sock` 并放入 docker CLI 跑通。容器内没有独立 dockerd。Jenkins 因此拥有宿主机 Docker 权限。
- Jenkins 构建出的镜像留在宿主机，没有推送仓库，也没有自动 load 进 kind 或 apply 到集群。
- 本环境没有 systemd，`dockerd` 是手工拉起的。
- 滚动实验的清单和 `scripts/demo-rollout.sh` 这次没有改。下午回归复跑通过，但 `evidence/verified/` 仍保留上午记录。

## 未验证

- k3s、minikube
- 把原滚动清单不加修改地直接 apply（原文含 `REPLACE_WITH_GIT_SHA`）
- 原蓝绿 / 金丝雀清单在补齐 Token 和版本环境变量后直接当作生产清单使用
- ClusterIP / kube-proxy 真实分流比例
- Ingress、Service Mesh 按权重金丝雀
- 就绪失败时滚动中断、探针配错导致的发布卡住
- Jenkins 在真实 Git 远程、凭据、多分支流水线上的运行
- Jenkins 容器内独立 dockerd，或把镜像推到远程仓库
- Jenkins 构建后自动部署到 kind
- 本目录 `ci/Jenkinsfile` 最小对照稿（跑通的是原 Jenkinsfile）
- 生产发布审批、制品库、配置中心

## 简历口径

可以写：在本地 kind 上部署 Java 服务，做过滚动发布和 `rollout undo`；apply 了蓝绿 / 金丝雀清单并记录副本、selector、Ready endpoint 和 `/api/version` 落点；本地 Jenkins 跑通现有 Jenkinsfile 的 Maven verify，并在挂载 docker.sock 后跑通镜像构建。

不要写：生产 Kubernetes 集群治理、精确 10% 金丝雀流量、kube-proxy 分流已验证、Jenkins 内完成集群发布、两份不同业务 JAR 的蓝绿切换。
