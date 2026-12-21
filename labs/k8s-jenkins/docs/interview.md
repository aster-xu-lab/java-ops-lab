# Kubernetes 与 Jenkins 面试题与参考答案

配合阅读：`labs/k8s-jenkins/README.md`、`deploy/`、`evidence/verified/`、原清单 `labs/java-cicd/deploy/k8s-rolling.yaml`、原 `labs/java-cicd/ci/Jenkinsfile`。  
答题尽量落到本次本地 kind / Jenkins 记录，避免只背名词。数字只描述 2026-12-21 这次运行。

---

## 一、本地集群

### Q1. 本地练习 Kubernetes，kind、k3s、minikube 怎么选？

**参考答案：**  
三者都能提供本地 API Server。kind 用 Docker 容器当节点，适合验证清单和滚动行为。k3s 是精简发行版，更接近一台轻量节点。minikube 驱动多，虚拟机或容器都能当底座。本实验环境能装 Docker，所以用 kind：节点 `k8s-jenkins-lab-control-plane` Ready，版本 `v1.32.2`。k3s 和 minikube 这次没有安装。

**追问：** 为什么 kind 里跑本地镜像要 `kind load docker-image`？  
kind 节点有自己的 containerd，默认看不到宿主机 Docker 镜像。不 load 就会去拉远程仓库，本地标签会 `ErrImagePull`。

### Q2. 教学清单为什么不能原样 `kubectl apply`？

**参考答案：**  
原滚动清单镜像是 `cicd-demo:REPLACE_WITH_GIT_SHA`，还引用 Secret `cicd-demo-secret`。占位符不替换、Secret 不存在时，Pod 起不来或根本不是可运行镜像名。本实验先替换占位符做 server dry-run，再在独立命名空间落地可执行副本。

**追问：** dry-run 通过等于发布成功吗？  
不等于。dry-run 只说明 API 能接受对象。还要看镜像能否拉取、探针是否通过、副本是否 Ready。

---

## 二、探针与副本

### Q3. startup、liveness、readiness 分别做什么？配错会怎样？

**参考答案：**  
startup 保护慢启动，成功前不跑另外两个探针。liveness 失败会重启容器。readiness 失败会把 Pod 从 Service 端点摘掉，但不一定重启。本清单三者路径分别是 `/actuator/health/liveness`、`/actuator/health/liveness`、`/actuator/health/readiness`。`prod` 下 readiness 还检查 `APP_API_TOKEN`，缺 Token 会 503，滚动时新 Pod 不会接流量。

**追问 1：** 为什么 liveness 不要依赖下游数据库？  
下游抖动会把还活着的进程杀掉，造成重启风暴。下游健康更适合放 readiness。

**追问 2：** 本次稳态看到了什么？  
v1、v2、回滚后，liveness 与 readiness 都是 HTTP 200，正文 `{"status":"UP"}`；Deployment `ready=3 available=3`。

### Q4. `replicas=3`、`ready=3`、`available=3`、`updated=3` 有什么差别？

**参考答案：**  
`replicas` 是当前 Pod 数，滚动 surge 时可能暂时大于期望副本。`ready` 是通过就绪探针的数量。`available` 还要满足 `minReadySeconds`。`updated` 是已经换成新模板的副本数。本次滚动采样里出现过 `ready=3 updated=1 available=3`，同时有一个 v2 Pod `READY=false`，说明新副本还没就绪，旧副本仍在扛流量。

**追问：** 为什么回滚快照里还能看到一个 v2 Pod？  
当时它已是 `Terminating`。`preStop` 里 `sleep 5` 加上优雅停机，旧 Pod 会短暂留在列表中。判断稳态要看 Deployment 的 ready/available，以及随后 version 接口。

---

## 三、滚动发布

### Q5. `maxUnavailable=0`、`maxSurge=1` 在这次实验里表现成什么样？

**参考答案：**  
期望 3 副本时，滚动期间可用副本不应低于 3，总数最多到 4。本次 `04-rolling-window.txt` 采样到 4 个 Pod：3 个 v1 仍 Ready，1 个 v2 尚未 Ready；随后 v2 陆续 Ready，v1 再退出。available 一直是 3。

**追问：** 如果改成 `maxUnavailable=1`、`maxSurge=0` 会怎样？  
可以不超额占用资源，但滚动中可用副本可能降到 2。容量紧的服务要先算清楚能不能少一个副本。

### Q6. 滚动发布时为什么新旧版本会同时对外？

**参考答案：**  
滚动是逐个替换。只要旧 Pod 还 Ready，Service 就会继续选中它们。本次用 `APP_VERSION` 和 `GIT_SHA` 区分：v1 是 `1.0.0` / `k8s-v1`，v2 是 `1.1.0` / `k8s-v2`。窗口期内如果去打 `/api/version`，理论上可能打到旧或新实例。本次脚本在滚动窗口没有持续打 version，只在稳态记录；面试时不要把“窗口期流量混合”说成已经逐请求统计过。

**追问：** 接口不兼容时滚动发布有什么风险？  
新旧并存期间，调用方可能打到任一版本。需要兼容协议，或改蓝绿 / 金丝雀并配合流量治理。

### Q7. 为什么这次 v1 和 v2 镜像 ID 相同，还能演示滚动？

**参考答案：**  
Deployment 滚动看的是 Pod 模板是否变化。本次把镜像标签从 `cicd-demo:k8s-v1` 改成 `cicd-demo:k8s-v2`，同时改了环境变量和 `release` 标签，所以 ReplicaSet 从 `6f488c6bbd` 换成 `7b76fc9d4b`。两个标签指向同一镜像 ID，版本差异来自 `APP_VERSION` 与 `GIT_SHA`。这能演示控制器滚动，但不能演示“两份不同 JAR 的制品切换”。

---

## 四、回滚

### Q8. `kubectl rollout undo` 回滚的是什么？

**参考答案：**  
它把 Deployment 模板恢复到上一修订，并再做一次滚动。本次 undo 后镜像回到 `cicd-demo:k8s-v1`，`/api/version` 回到 `version=1.0.0`、`gitSha=k8s-v1`，副本 `3/3`。`rollout history` 在回滚后看到修订 2 和 3：修订号继续往前加，不会退回成 1。

**追问 1：** 为什么 history 里修订 1 在回滚后看不到了？  
默认只展示仍保留的 ReplicaSet。旧修订是否还在，取决于 `revisionHistoryLimit`。本次设了 5，但 undo 之后输出只列出 2 和 3，说明当时可见历史已被控制器整理。口述时以当次 `07-rollback-ready.txt` 为准。

**追问 2：** undo 之后为什么提示 last-applied-configuration？  
资源之前用 `kubectl apply` 管理。undo 改的是 live spec，不一定改 annotation。后续再 apply 旧清单可能把回滚结果覆盖回去。生产上要统一用声明式清单或发布系统，不要混用。

### Q9. 回滚失败常见原因有哪些？

**参考答案：**  
上一修订的镜像已被删、配置或 Secret 已变、数据库迁移不可逆、`revisionHistoryLimit` 太小、新版本已经把不兼容数据写进去。应用回滚解决不了不可逆的数据变更。本次能回到 v1，是因为镜像还在节点上，且服务无持久化状态。

---

## 五、Jenkins

### Q10. 声明式 Jenkinsfile 的 `agent any`、`stages`、`post` 各做什么？

**参考答案：**  
`agent any` 表示任意可用节点执行。`stages` 按顺序跑 Checkout、Maven Verify、Image。`post { always { ... } }` 无论成败都收集测试报告和 JAR。原 Jenkinsfile 把 `junit` 和 `archiveArtifacts` 放在 Maven 阶段的 `always` 里，失败时也能留下报告。

**追问：** `disableConcurrentBuilds()` 有什么用？  
避免同一作业并行改同一工作区或抢同一部署目标。

### Q11. 为什么原 Jenkinsfile 第一次在本地 Jenkins 上失败？

**参考答案：**  
有两道和业务代码无关的门槛。第一次：SCM 是 `file:///repo`，Jenkins Git 插件默认拒绝本地目录检出，日志为 `Checkout of Git remote 'file:///repo' aborted because it references a local directory`。第二次：流水线写了 `timestamps()`，但没装 Timestamper 插件，报 `Invalid option type "timestamps"`。装上插件并允许本地检出后，build 3 才 `SUCCESS`。

**追问：** 这说明面试里该怎么讲“流水线即代码”？  
Jenkinsfile 能进仓库，不等于控制器已经具备插件、凭据和安全策略。失败要先看是控制器环境问题，还是构建本身失败。

### Q12. 本次 Jenkins 实际跑过哪些步骤？哪些没跑？

**参考答案：**  
跑过：检出当前分支、`./mvnw -B verify`、8 个测试失败 0、JaCoCo `All coverage checks have been met.`、记录 JUnit、归档 JAR。没跑：Image 阶段，因为条件是 `fileExists('/usr/bin/docker')`，Jenkins 容器内没有 docker，日志为 `Stage "Image" skipped due to when conditional`。宿主机 Docker 构建镜像是另一条路径，不能说成 Jenkins 已经构建镜像。

**追问：** Jenkins 和 GitHub Actions 在本仓库怎么分工？  
`main` 上可重复的门禁目前以 GitHub Actions 为准。Jenkins 这次证明原 Jenkinsfile 能在本地控制器执行 Maven 门禁。两者都还没有接到真实制品库和生产发布审批。

### Q13. Jenkins 凭据和 Kubernetes Secret 在本实验里分别怎么处理？

**参考答案：**  
K8s 用 Secret `cicd-demo-secret` 注入 `APP_API_TOKEN`，`/api/version` 只返回 `apiTokenConfigured=true`，不回显值。Jenkins 这次没有配置生产凭据，本地控制器还跳过了安装向导，属于实验环境，不能当成安全基线。

---

## 六、排障

### Q14. Pod 一直 `Running` 但 `READY=0/1`，你先看什么？

**参考答案：**  
先看 readiness 失败原因：`kubectl describe pod` 的探针事件、应用日志、依赖的 Secret/ConfigMap。本次滚动窗口里 v2 新 Pod 先 `READY=false`，随后变 true，属于启动未完成。若一直 false，再查 `/actuator/health/readiness` 是否 503，以及 prod Token 是否注入。

**追问：** `CrashLoopBackOff` 和 `ImagePullBackOff` 怎么分流？  
前者是容器反复退出，看应用日志和 liveness。后者是镜像名、拉取权限或 kind 未 load 本地镜像。

### Q15. 滚动卡住，`rollout status` 不结束，怎么查？

**参考答案：**  
看新 ReplicaSet 是否创建、新 Pod 是否 Pending/未就绪、旧 Pod 是否卡在 Terminating、资源是否不够导致 surge 失败。本次脚本在滚动中采样 `updated` 与每个 Pod 的 READY/IMAGE，就是为了留下窗口证据。

### Q16. 本地 Jenkins 构建成功，但集群仍是旧版本，可能断在哪？

**参考答案：**  
Jenkins 只完成了 Maven verify，没有把镜像部署到 kind。构建成功不等于发布成功。还缺：镜像标签、kind load 或仓库推送、`kubectl apply`、rollout 观察。本实验这几步是分开做的。

---

## 七、发布策略对照

### Q17. 滚动、蓝绿、金丝雀怎么选？本仓库哪些清单验证过？

**参考答案：**  
滚动省资源，但窗口期新旧并存。蓝绿切 Service selector，回滚快，代价是双倍副本。金丝雀先放少量新副本，依赖指标对比。本次只在 kind 上验证了滚动清单的可执行副本。原蓝绿、金丝雀 YAML 仍未 apply。

**追问：** 回滚时蓝绿和滚动差在哪？  
蓝绿通常把流量切回旧颜色。滚动回滚是再做一次反向滚动，中间仍可能新旧并存。

---

## 八、综合口述

### Q18. 如果面试官说“讲一次你做过的 Java 服务发布和回滚”，怎么用本实验组织？

**参考答案：**  
先交代边界：本地 kind 单节点，服务是仓库里的 `cicd-demo`。然后按顺序讲：构建镜像并 load 进节点；3 副本起来后看探针和 `/api/version`；按 `maxUnavailable=0`、`maxSurge=1` 滚到 v2，窗口里 available 保持 3；`rollout undo` 后 version 回到 `1.0.0`。最后主动说限制：v1/v2 是同一镜像的两个标签，Jenkins 只跑通了 Maven 门禁，没有在 Jenkins 里完成集群发布。
