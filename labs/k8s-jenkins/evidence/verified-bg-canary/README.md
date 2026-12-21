# 蓝绿、金丝雀与 Jenkins 镜像证据

采集时间：2026-12-21 约 11:54–12:04（Asia/Shanghai）。数字只对这次运行有效。

## 原清单

| 文件 | 内容 |
|------|------|
| `01b-original-asis-first-attempts.txt` | 节点尚无占位标签时的前两次 as-is 拉镜像失败 |
| `01-original-blue-green-apply.txt` / `02-original-blue-green-asis.txt` | 干净集群上原蓝绿 as-is：`ErrImagePull` / `ContainerCreating` |
| `03-original-canary-apply.txt` / `04-original-canary-asis.txt` | 原金丝雀 as-is 同样拉不到 `STABLE_SHA` |
| `05`–`07` | kind load 同名标签后，原蓝绿 Pod Running 但 Ready=false，readiness 503，缺 Token |
| `08`–`10` | 原金丝雀同样 9+1 Running、Ready 为空，`gitSha=local` |

## 可执行蓝绿 / 金丝雀

| 文件 | 内容 |
|------|------|
| `00-nodes.txt` | kind 节点 Ready，`v1.32.2` |
| `00b-kube-proxy-limit.txt` | kube-proxy `xt_statistic` 缺失，ClusterIP 不可用 |
| `00b-clusterip-diagnosis.txt` | ClusterIP 超时，Pod IP 可访问 |
| `13`–`15` | 蓝绿两色 3/3，Service 指向 blue，endpoint 采样 100 次都是 `1.0.0/k8s-blue` |
| `16`–`18` | selector 切到 green，endpoint 换成绿 Pod，100 次都是 `1.1.0/k8s-green` |
| `19`–`21` | selector 切回 blue，100 次回到 `1.0.0/k8s-blue`，绿副本仍在 |
| `22`–`24` | 金丝雀 stable 9/9、canary 1/1；按 Ready endpoint 轮询 100 次：stable 90、canary 10 |
| `25`–`26` | canary 缩到 0 后，100 次都是 `1.0.0/k8s-stable` |

流量采样方法是直连 Ready endpoint IP，不是 kube-proxy 分流。

## Jenkins 镜像

| 文件 | 内容 |
|------|------|
| `jenkins-image-docker-in-container.txt` | 容器内 `/usr/bin/docker` 可访问宿主机 Docker 29.1.3 |
| `jenkins-image-console.txt` | 原 Jenkinsfile 全流程日志，含 `docker build` |
| `jenkins-image-build-api.json` | build 1 `SUCCESS`，耗时 22203 ms，测试 8/0，检出 `4bcf291` |
| `jenkins-image-test-report.json` | 8 通过，0 失败 |
| `jenkins-image-host-images.txt` | 宿主机出现 `cicd-demo:4bcf291d2be1bf8f56d9d817ec76a6d4810a752f` |

## 滚动回归

本次复跑 `scripts/demo-rollout.sh`：v1 `1.0.0/k8s-v1`，滚动窗口 available=3，v2 `1.1.0/k8s-v2`，undo 后回到 `1.0.0/k8s-v1`。仓库里 `evidence/verified/` 仍保留 2026-12-21 上午那次滚动记录，没有用这次回归数字覆盖。
