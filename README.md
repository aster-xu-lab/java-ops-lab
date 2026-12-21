# java-ops-lab

Java 生产运维与面试练习仓库。面向面试口述与本地复现，材料用中文。

## 模块

| 模块 | 路径 | 说明 |
|------|------|------|
| Java CI/CD | [`labs/java-cicd/`](labs/java-cicd/README.md) | 构建缓存、质量门禁、制品、镜像分层、配置密钥、发布回滚、健康检查与面试题 |
| JVM 调优 | [`docs/jvm-tuning/`](docs/jvm-tuning/README.md) | 讲义、面试题、本地实验 `labs/jvm-tuning/` |
| 线上排查 | [`docs/prod-troubleshooting/`](./docs/prod-troubleshooting/) | 定界方法、12 个场景、命令、面试题与追问答案 |
| 线上排查实验 | [`labs/prod-troubleshooting/`](./labs/prod-troubleshooting/) | Spring Boot 故障注入 + 一键验证脚本 |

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

## 和未合并 PR 的关系

线程池打满的独立 Lab 见未合并 PR：https://github.com/aster-xu-lab/java-ops-lab/pull/1 （`labs/drill-01-thread-pool/`，基于 `main` 的另一条分支）。

本模块从 `main` 新开，**不改那个 PR**。S03b「Tomcat 工作线程被慢下游占满」复用了同一思路：Tomcat 线程故意设小、库存 HTTP sleep、管理端口看 `tomcat.threads.busy`、jstack 看 `RestTemplate` / `NioSocketImpl`。本模块自己带一份 `inventory-mock`，不依赖 PR #1 合并。

已有口述演练（线程池打满）仍可作为 S03b 的对照读物；本仓库文档把范围扩到 CPU、内存、连接池、慢 SQL、死锁、GC、定界、集群差异、止血与根治。
