# 学习留痕：本地 Kubernetes 滚动回滚与 Jenkins

- 日期：2026-12-21（Asia/Shanghai）
- 仓库：`aster-xu-lab/java-ops-lab`
- 基线：`main`（`57aed22`）
- 分支：`cursor/k8s-jenkins-lab-3828`
- PR：https://github.com/aster-xu-lab/java-ops-lab/pull/11
- 合并：2026-12-21 11:08（Asia/Shanghai），合并提交 `2c62b083076aba1c30109f58bb4ae92dffcf9cdd`
- 范围：只新增 `labs/k8s-jenkins/`。当时未改根 `README.md`。

## 已验证事实

把 `labs/java-cicd` 里此前未执行的滚动清单和 Jenkinsfile，尽量在本机跑通：

1. 安装 Docker 29.1.3、kind 0.27.0、kubectl 客户端 1.38.0，创建 kind 集群（节点 Kubernetes `v1.32.2`）。
2. 用现有 `labs/java-cicd/app` 构建 `cicd-demo` 镜像，部署 3 副本，记录探针与副本。
3. 按 `maxUnavailable=0`、`maxSurge=1` 滚动到 v2，再 `rollout undo` 回滚。
4. 启动本地 Jenkins 2.580.3，跑现有 `labs/java-cicd/ci/Jenkinsfile`。
5. 新增中文说明、限制说明、面试题与参考答案。

验证时间约 2026-12-21 10:49–10:58（Asia/Shanghai）。数字只对这次运行有效。

### Kubernetes

| 步骤 | 当次看到的证据 |
|------|----------------|
| 节点 | `k8s-jenkins-lab-control-plane` Ready，`v1.32.2` |
| 原清单 | 替换 `REPLACE_WITH_GIT_SHA` 后 server dry-run 通过 |
| v1 | Deployment `3/3`，三个 Pod Ready，镜像 `cicd-demo:k8s-v1` |
| v1 探针 | liveness / readiness HTTP 200，`{"status":"UP"}` |
| v1 版本 | `version=1.0.0`，`gitSha=k8s-v1`，`prod`，`apiTokenConfigured=true` |
| 滚动窗口 | 见到 4 个 Pod；v2 先 `READY=false`；`available=3` |
| v2 | `3/3`，`version=1.1.0`，`gitSha=k8s-v2`，探针 UP |
| 回滚 | undo 后回到 `k8s-v1` / `1.0.0`，`3/3`，探针 UP |

`k8s-v1` 与 `k8s-v2` 是同一镜像 ID 的两个标签。版本差异来自 `APP_VERSION` 和 `GIT_SHA`。

证据：`labs/k8s-jenkins/evidence/verified/`

### Jenkins

| 步骤 | 当次看到的证据 |
|------|----------------|
| 控制器 | `jenkins/jenkins:lts-jdk21`，Jenkins `2.580.3`，容器内 Temurin `21.0.13.1` |
| build 1 | 失败：默认拒绝 `file:///repo` 本地检出 |
| build 2 | 失败：未装 Timestamper，`timestamps()` 非法 |
| build 3 | `SUCCESS`，耗时 21298 ms；测试 8 通过、0 失败；`All coverage checks have been met.`；归档 `cicd-demo-1.0.0.jar` |
| Image 阶段 | 跳过，容器内没有 `/usr/bin/docker` |

Jenkins 当时检出的提交是 `57aed22`，因为新实验文件尚未提交。跑的是 `main` 上已有的 Jenkinsfile，内容未被这次改动。

证据：`labs/k8s-jenkins/evidence/verified/jenkins-summary.txt`

### GitHub Actions

提交 `84fb45e4056bfda1019a02f42498475487ab6907` 上，PR 检查 10 项全部成功（push 与 pull_request 各跑一遍同一工作流）。这些检查覆盖的是仓库原有 Java CI/CD 流水线，不是 kind 滚动或本地 Jenkins。

## 未验证 / 限制

- k3s、minikube
- 原蓝绿、金丝雀清单 apply
- 原滚动清单不经替换直接 apply
- 探针失败导致滚动中断
- Jenkins 远程 Git、凭据、多分支、容器内构建镜像
- 本目录最小 `ci/Jenkinsfile`（本次跑通的是原 Jenkinsfile）
- 生产集群、制品库、发布审批

## 简历表述（仅使用已验证事实）

可写：

- 在 `java-ops-lab` 新增本地 Kubernetes / Jenkins 实验：kind 单节点部署 Java 服务，演示滚动发布与回滚，并记录探针与副本状态。
- 本地 Jenkins 跑通现有 Jenkinsfile 的 Maven verify 与测试报告归档。

不要写：

- 生产 Kubernetes 发布次数、耗时下降、故障率。
- Jenkins 已完成镜像构建或生产发布。
- 把同一镜像的两个标签说成两份不同业务制品。
- 蓝绿、金丝雀、k3s、minikube 已经落地。

## 相关路径

- 模块说明：`labs/k8s-jenkins/README.md`
- 面试题：`labs/k8s-jenkins/docs/interview.md`
- 限制：`labs/k8s-jenkins/docs/limitations.md`
- 证据：`labs/k8s-jenkins/evidence/verified/`
