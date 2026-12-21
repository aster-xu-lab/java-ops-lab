# 学习留痕：未验证项补跑

- 日期：2026-12-21（Asia/Shanghai）
- 仓库：`aster-xu-lab/java-ops-lab`
- 基线：`main` @ `57aed22`
- 分支：`cursor/unverified-followup-da23`
- PR：https://github.com/aster-xu-lab/java-ops-lab/pull/9
- 合并：2026-12-21 11:08（Asia/Shanghai），合并提交 `33e03550c955e3628a41dfb1033c8ad0dc768887`
- 范围：补跑此前写明的未验证项；未重写已有模块。当时未改根 `README.md`。

## 已验证事实

按任务把此前写明的未验证项尽量在本机补跑，并把证据写进对应模块的补充说明：

- 线上排查：`docs/prod-troubleshooting/followup-mysql-redis-mat.md`
- JVM：`docs/jvm-tuning/followup-jdk-8-11-17.md`
- CI/CD：`labs/java-cicd/docs/followup-docker-healthcheck.md`
- 线程池 Lab Compose：`labs/drill-01-thread-pool/evidence/followup/README.md`

本环境没有 systemd，MySQL / Redis / Docker 守护进程是手工拉起的。

### 真实 MySQL 慢日志与锁等待

- 安装并启动 MySQL 8.0.46
- 慢日志记下 `SELECT SLEEP(1)`，`Query_time: 1.000181`
- 无索引 `LIKE` 扫描 10000 行，因 `log_queries_not_using_indexes` 入慢日志，`Query_time: 0.004677`
- 锁等待：`PROCESSLIST` 中 waiter 状态 `updating`；`sys.innodb_lock_waits` 有记录；InnoDB 状态出现 `LOCK WAIT` / `WAITING 2 SEC`；持锁事务结束后 waiter 成功，耗时 6994ms

证据：`labs/prod-troubleshooting/evidence/followup/mysql-*.txt`

### Redis

- Redis 7.0.15，`PING` 返回 `PONG`
- `SET`/`GET`/`EXPIRE` 成功
- `SLOWLOG` 在阈值 0 时能看到命令
- `BLPOP` 期间 `blocked_clients:1`，`LPUSH` 后返回 `job-1`
- `DEBUG SLEEP` 被默认配置拒绝，未假装跑过

证据：`labs/prod-troubleshooting/evidence/followup/redis-*.txt`

### Docker

- 安装 Docker 29.1.3，手工启动 dockerd
- `hello-world` 成功
- 构建 `labs/java-cicd/app` 镜像成功
- `labs/drill-01-thread-pool` 的 Compose 构建并启动两个容器；inventory health UP；`/api/order/detail` 在默认 delay 下返回 504

### MAT 分析 heap dump（headless）

- 下载 Eclipse MAT 1.17.0
- 用实验 01 同类程序生成约 19MB dump
- `ParseHeapDump.sh` 产出 Leak Suspects / Overview / Top Components
- 支配树第一名 `jvmlab.HeapOom`，retained 15729312 字节，占 93.78%
- 未打开 MAT 桌面 GUI

证据：`labs/prod-troubleshooting/evidence/followup/mat-*.txt`

### JDK 8 / 11 / 17 复跑 JVM 实验

- 已安装 OpenJDK 8u514、11.0.33、17.0.21
- JDK 17、11：原 `run-all.sh` 九项全部 PASS
- JDK 8：原脚本 01/02/03/09 PASS；04/05/08 因 `-Xlog` 失败；06/07 因 `ProcessHandle` 编译失败
- JDK 8 口径补跑 `scripts/jdk8-followup.sh` 全部 PASS：PrintGCDetails、三收集器、jstat 区分 CPU/GC、jcmd/jmap、调参回滚

证据：`labs/jvm-tuning/evidence/followup/`

### 容器 HEALTHCHECK 等到 healthy

- 容器启动后 Health 先是 `starting`
- 约 10 秒后变为 `healthy`，`FailingStreak=0`
- 同时 readiness / liveness HTTP 200
- 上次 Actions 只看到 readiness，Health 仍为 starting；这次补上了 healthy

证据：`labs/java-cicd/evidence/followup/health-timeline.txt`

## 未验证 / 限制

补跑当时仍未覆盖、后来由独立实验补上的项：

- Redis Cluster 与 Java 应用接入 Redis 超时：见 `docs/learning/redis-cluster-timeout.md`
- Kubernetes / `kubectl apply` 与 Jenkins：见 `docs/learning/k8s-jenkins.md`

仍未验证：

- MAT 桌面 GUI 手工操作
- CMS、ZGC、Shenandoah 对比
- 生产流量、主从延迟、公司 APM
- JDK 8 直接跑通原 `run-all.sh`（原脚本面向 JDK 9+ 日志与 API）

## 简历表述（仅使用已验证事实）

可写：在 java-ops-lab 补做本地 MySQL 慢日志与行锁等待、Redis 阻塞客户端、Docker 镜像与 HEALTHCHECK healthy、MAT headless 支配树，以及 JDK 8/11/17 的 JVM 实验对照。

不要写：生产库调优、把这次单机 Redis 说成集群治理、MAT GUI 深度分析生产 dump。Kubernetes 与 Jenkins 以 `docs/learning/k8s-jenkins.md` 的已验证范围为准。

## 相关路径

- `docs/prod-troubleshooting/followup-mysql-redis-mat.md`
- `docs/jvm-tuning/followup-jdk-8-11-17.md`
- `labs/java-cicd/docs/followup-docker-healthcheck.md`
- `labs/drill-01-thread-pool/evidence/followup/README.md`
