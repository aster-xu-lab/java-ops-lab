# java-ops-lab

Java 生产运维与面试练习仓库。面向面试口述与本地复现，材料用中文。

## 模块

| 模块 | 路径 | 说明 |
|------|------|------|
| Java CI/CD | [`labs/java-cicd/`](labs/java-cicd/README.md) | 构建缓存、质量门禁、制品、镜像分层、配置密钥、发布回滚、健康检查与面试题 |
| JVM 调优 | [`docs/jvm-tuning/`](docs/jvm-tuning/README.md) | 讲义、面试题、本地实验 `labs/jvm-tuning/` |
| 线上排查 | [`docs/prod-troubleshooting/`](./docs/prod-troubleshooting/) | 定界方法、12 个场景、命令、面试题与追问答案 |
| 线上排查实验 | [`labs/prod-troubleshooting/`](./labs/prod-troubleshooting/) | Spring Boot 故障注入 + 一键验证脚本 |
| 线程池打满 Lab | [`labs/drill-01-thread-pool/`](./labs/drill-01-thread-pool/) | 演练 01：慢下游把 Tomcat 工作线程打满，本地一键复现 + jstack |
| 并发（死锁以外） | [`labs/concurrency-beyond-deadlock/`](./labs/concurrency-beyond-deadlock/) | 活锁、线程饥饿、错误锁顺序导致的长时间重试 |
| 连接泄漏 | [`labs/connection-leak/`](./labs/connection-leak/) | 借出连接不归还，请求结束后池仍耗尽 |
| 发布回滚 | [`labs/release-rollback/`](./labs/release-rollback/) | 本机原地、蓝绿、滚动发布后再回到上一版本 |
| Redis Cluster 与超时 | [`labs/redis-cluster-timeout/`](./labs/redis-cluster-timeout/) | 槽位、MOVED、主从、故障转移，以及 Java 客户端超时与 BLPOP |
| Kubernetes 与 Jenkins | [`labs/k8s-jenkins/`](./labs/k8s-jenkins/) | 本地 kind 滚动发布与回滚，Jenkins 跑通现有 Jenkinsfile |
| 补跑说明 | 见下方「补跑说明」 | MySQL / Redis / MAT、JDK 8/11/17、Docker HEALTHCHECK、Compose |

## 学习留痕

各模块落地后的已验证事实与简历表述：

- [Java CI/CD](docs/learning/cicd.md)
- [JVM 调优](docs/learning/jvm-tuning.md)
- [线上排查](docs/learning/prod-troubleshooting.md)
- [过时说明修正](docs/learning/readme-fix.md)
- [线上排查面试题加厚](docs/learning/prod-troubleshooting-qa-expand.md)
- [并发、连接泄漏与发布回滚](docs/learning/concurrency-leak-rollback.md)
- [未验证项补跑](docs/learning/unverified-followup.md)
- [Redis Cluster 与客户端超时](docs/learning/redis-cluster-timeout.md)
- [本地 Kubernetes 与 Jenkins](docs/learning/k8s-jenkins.md)

## 本地快速验证 CI/CD 模块

需要 JDK 21。无 Docker 时仍可跑 Maven / Gradle / JAR 冒烟：

```bash
chmod +x labs/java-cicd/scripts/*.sh
./labs/java-cicd/scripts/local-verify.sh
```

流水线定义见 [`.github/workflows/java-cicd.yml`](.github/workflows/java-cicd.yml)。

## 怎么跑线上排查模块

依赖：JDK 21、Maven 3.8+、curl、python3。本模块默认本地进程模式，不依赖 Docker。

```bash
cd labs/prod-troubleshooting
./scripts/start.sh
./scripts/verify-all.sh    # 按场景复现并写 evidence/verified/
./scripts/cleanup.sh
```

## 线程池打满 Lab 快速开始

```bash
cd labs/drill-01-thread-pool
./scripts/reproduce.sh
./scripts/cleanup.sh
```

## 线上排查模块和线程池 Lab 的关系

线程池打满的独立 Lab 见 [`labs/drill-01-thread-pool/`](./labs/drill-01-thread-pool/)。

线上排查模块的 S03b「Tomcat 工作线程被慢下游占满」复用了同一思路：Tomcat 线程故意设小、库存 HTTP sleep、管理端口看 `tomcat.threads.busy`、jstack 看 `RestTemplate` / `NioSocketImpl`。该模块自己带一份 `inventory-mock`，不依赖线程池 Lab。

已有口述演练（线程池打满）仍可作为 S03b 的对照读物；线上排查文档把范围扩到 CPU、内存、连接池、慢 SQL、死锁、GC、定界、集群差异、止血与根治。

## 怎么跑并发、连接泄漏与发布回滚

三个实验都需要完整 JDK 21（`javac`、`jstack`；发布回滚还需要 `jar`）、curl、python3。不需要 Maven、Docker。

```bash
cd labs/concurrency-beyond-deadlock
chmod +x scripts/*.sh
./scripts/verify-all.sh
./scripts/cleanup.sh
```

```bash
cd labs/connection-leak
chmod +x scripts/*.sh
./scripts/verify-all.sh
./scripts/cleanup.sh
```

```bash
cd labs/release-rollback
chmod +x scripts/*.sh
./scripts/verify-all.sh
./scripts/cleanup.sh
```

## 怎么跑 Redis Cluster 与超时

依赖：Redis 7（`redis-server` / `redis-cli`）、完整 JDK 21、curl、python3。不需要 Maven、Docker、Sentinel。Cluster 节点端口 `7101`–`7106`，单机 Redis `7110`，Java 演示 `18110`。

```bash
cd labs/redis-cluster-timeout
chmod +x scripts/*.sh
./scripts/verify-all.sh
./scripts/cleanup.sh
```

## 怎么跑 Kubernetes 与 Jenkins

依赖：Docker、kind、kubectl。脚本会构建 `labs/java-cicd/app` 镜像。本实验在单节点 kind 上执行，不是生产集群。

```bash
chmod +x labs/k8s-jenkins/scripts/*.sh
./labs/k8s-jenkins/scripts/setup-cluster.sh
./labs/k8s-jenkins/scripts/demo-rollout.sh
./labs/k8s-jenkins/scripts/run-jenkins.sh
```

## 补跑说明

此前写明未验证、后来在本机补跑过的项，说明与证据如下。这些补跑没有改原实验脚本逻辑。

| 补跑 | 说明 | 证据 |
|------|------|------|
| MySQL 慢日志与锁等待、Redis、MAT | [`docs/prod-troubleshooting/followup-mysql-redis-mat.md`](docs/prod-troubleshooting/followup-mysql-redis-mat.md) | [`labs/prod-troubleshooting/evidence/followup/`](labs/prod-troubleshooting/evidence/followup/) |
| JDK 8 / 11 / 17 复跑 JVM 实验 | [`docs/jvm-tuning/followup-jdk-8-11-17.md`](docs/jvm-tuning/followup-jdk-8-11-17.md) | [`labs/jvm-tuning/evidence/followup/`](labs/jvm-tuning/evidence/followup/) |
| Docker 镜像与 HEALTHCHECK 等到 healthy | [`labs/java-cicd/docs/followup-docker-healthcheck.md`](labs/java-cicd/docs/followup-docker-healthcheck.md) | [`labs/java-cicd/evidence/followup/`](labs/java-cicd/evidence/followup/) |
| 线程池 Lab 的 Docker Compose | [`labs/drill-01-thread-pool/evidence/followup/README.md`](labs/drill-01-thread-pool/evidence/followup/README.md) | [`labs/drill-01-thread-pool/evidence/followup/`](labs/drill-01-thread-pool/evidence/followup/) |

JDK 11 / 17 可直接跑原脚本；JDK 8 用补跑脚本：

```bash
cd labs/jvm-tuning
./scripts/run-all.sh
```

```bash
# 先把 JAVA_HOME 指到本机 JDK 8
./labs/jvm-tuning/scripts/jdk8-followup.sh
```

线程池 Lab 的 Compose 复现：

```bash
cd labs/drill-01-thread-pool
docker compose up -d --build
```
