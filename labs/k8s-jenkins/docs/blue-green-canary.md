# 蓝绿、金丝雀与 Jenkins 镜像

把上次未执行的原蓝绿、金丝雀清单，以及 Jenkins Image 阶段，尽量在本机跑通。滚动回滚实验仍用原来的 `scripts/demo-rollout.sh` 和命名空间 `k8s-jenkins-lab`，本页实验使用独立命名空间 `k8s-bg-canary-lab`。

## 为什么不能只 apply 原清单

原文件：

- `labs/java-cicd/deploy/k8s-blue-green.yaml`
- `labs/java-cicd/deploy/k8s-canary.yaml`

本次实际看到：

1. 干净节点上 as-is apply 后，镜像是 `cicd-demo:BLUE_SHA` / `STABLE_SHA`，Pod `ErrImagePull` 或一直 `ContainerCreating`。
2. `kind load` 同名标签后，容器能起来，但镜像默认 `prod`，原清单没有 `APP_API_TOKEN`，readiness 503，Deployment Ready=0。
3. 原清单没有 `GIT_SHA` / `APP_VERSION`，即使将来补上 Token，蓝绿两色的 `/api/version` 也会一样，看不出切流。

因此原文件继续保留教学原文。可执行副本在：

- `deploy/k8s-blue-green.yaml`
- `deploy/k8s-canary.yaml`

## 复现

```bash
chmod +x labs/k8s-jenkins/scripts/*.sh
./labs/k8s-jenkins/scripts/setup-cluster.sh
./labs/k8s-jenkins/scripts/demo-blue-green-canary.sh
./labs/k8s-jenkins/scripts/run-jenkins-image.sh
```

蓝绿观察：

```bash
kubectl -n k8s-bg-canary-lab get deploy,po,svc,endpoints
kubectl -n k8s-bg-canary-lab patch svc cicd-demo --type merge -p '{"spec":{"selector":{"app":"cicd-demo","color":"green"}}}'
```

金丝雀观察副本：

```bash
kubectl -n k8s-bg-canary-lab get deploy cicd-demo-stable cicd-demo-canary
```

## 2026-12-21 当次结果（只对这次运行有效）

验证时间约 11:54–12:05（Asia/Shanghai）。Jenkins 在提交 `4bcf291` 之后复跑，镜像标签对应该提交。

| 步骤 | 结果 |
|------|------|
| 原蓝绿 / 金丝雀 as-is | 拉镜像失败 |
| 原清单 load 同名标签后 | Pod Running，readiness 503，`apiTokenConfigured=false` |
| 可执行蓝绿 | blue 3/3、green 3/3；selector=blue 时 endpoint 为 3 个蓝 Pod |
| 蓝绿切绿 | selector=green，endpoint 换成 3 个绿 Pod；100 次 `/api/version` 都是 `1.1.0` / `k8s-green` |
| 蓝绿回滚 | selector 切回 blue，100 次回到 `1.0.0` / `k8s-blue`；绿 Deployment 仍 3/3 |
| 可执行金丝雀 | stable 9/9，canary 1/1，Service selector 只有 `app=cicd-demo`，endpoint 共 10 个 |
| 金丝雀 endpoint 轮询 | 100 次中 stable 90、canary 10 |
| 金丝雀回滚 | canary replicas=0 后，100 次都是 `1.0.0` / `k8s-stable` |
| Jenkins Image | `docker build -t cicd-demo:4bcf291d2be1bf8f56d9d817ec76a6d4810a752f .` 成功，build `SUCCESS`，耗时 22203 ms |

`k8s-blue` / `k8s-green` / `k8s-stable` / `k8s-canary` 以及 Jenkins 打出的 SHA 标签，当次都指向同一镜像 ID `sha256:54ef85d2e4c17b75c7fc5070147154aca4b47a33dea7a8f055d58d25d49c6bd5`。版本差异来自环境变量。

## 流量怎么记的

本环境内核缺少 `xt_statistic`，kube-proxy 日志反复出现：

`Failed to execute iptables-restore` / `Extension statistic revision 0 not supported`

因此 ClusterIP 访问超时。`kubectl port-forward svc/...` 会固定到单个 Pod，上次误用时金丝雀 100 次全是 stable。

脚本改为：列出 Service 当前 Ready endpoint，从集群内 Pod 直连这些 IP 并轮询。蓝绿切流后 endpoint 集合变化，所以 100 次版本跟着变。金丝雀 90/10 是 10 个 Ready endpoint 轮询的结果，用来证明金丝雀副本已经进入 Service 后端；这不是 kube-proxy 实测分流比例。

## Jenkins 镜像怎么跑通的

原 Jenkinsfile 的 Image 阶段条件是容器内存在 `/usr/bin/docker`。默认 `jenkins/jenkins:lts-jdk21` 没有这个文件，所以上次被跳过。

这次 `scripts/run-jenkins-image.sh`：

1. 挂载宿主机 `/var/run/docker.sock`
2. 把宿主机 docker CLI 复制到容器 `/usr/bin/docker`
3. 给 Jenkins 进程加上 docker 组
4. 继续跑未改动的 `labs/java-cicd/ci/Jenkinsfile`

限制见 `docs/limitations.md`。Jenkins 构建出的镜像停在宿主机 Docker，没有自动 `kind load`，也没有部署到集群。
