# 线上排查面试模块

目标：能把一次线上故障讲成「现象 → 定界 → 假设 → 取证 → 结论 → 止血/根治」，并且能在本机把 12 个场景亲手跑出来。

## 阅读顺序

1. [排查方法论](./playbook.md)：先定界，再动手。含日志监控、单实例/集群、止血与根治。
2. [场景手册](./scenarios.md)：每个场景的现象、步骤、命令、预期、本机证据、限制。
3. [命令速查](./commands.md)：CPU / 线程 / 堆 / GC / 池指标。
4. [面试题与参考答案](./interview-qa.md)：主问题 + 追问，都给可口述答案。
5. [复现限制](./limitations.md)：哪些能本地完整复现，哪些只能近似。
6. 动手：[labs/prod-troubleshooting](../../labs/prod-troubleshooting/)。

## 场景一览

| 编号 | 场景 | 本地复现 | 关键证据 |
|------|------|----------|----------|
| S01 | CPU 高 | 完整 | `top -H` 热点线程 + jstack `FaultController.cpu` |
| S02 | 内存泄漏 | 完整 | `leakBytes` 上涨、histo 里 `[B` 居前 |
| S02b | 堆 OOM | 完整（小堆进程） | 日志 `OutOfMemoryError: Java heap space` |
| S03 | 业务线程池打满 | 完整 | `bizActive=2`、`RejectedExecutionException` |
| S03b | Tomcat 线程被慢下游占满 | 完整 | `tomcat.threads.busy=10`、栈在 `RestTemplate` |
| S04 | 连接池打满 | 完整（H2 + Hikari） | active=2、pending>0、`Connection is not available` |
| S05 | 下游超时 | 完整（mock HTTP） | 读超时 8s 后 `inventory_timeout` / `Read timed out` |
| S06 | 慢 SQL | 部分：可控慢 SQL 完整；缺索引扫描只有几十毫秒 | `SLEEP_MS` 耗时、索引 vs 扫描对照 |
| S07 | 死锁 | 完整 | jstack `Found one Java-level deadlock` |
| S08 | 锁竞争（非死锁） | 完整 | 大量 `BLOCKED`，无 deadlock 关键字 |
| S09 | GC 导致接口抖动 | 完整（小堆 + SerialGC 放大停顿） | Full GC 百毫秒级、旁路 `/api/ok` P99 上升 |
| S10 | 日志与监控定界 | 完整 | access 日志按 path 区分快慢，带 trace/instance |
| S11 | 单实例 vs 集群 | 部分：两进程模拟，无真实负载均衡/K8s | 共享下游 A/B 一起慢；只打 A 时 B 仍快 |
| S12 | 止血与根治 | 完整 | 缩短超时快速失败；下游恢复后延迟回落 |

S10 / S11 / S12 是横切能力，叠在前面的故障上练，不算另起一套业务系统。

## 和演练 01 的关系

Project 里已有「高峰期接口超时 / 线程池打满」口述演练。本模块的 S03b 是它的实验版，并补上 CPU 不高时如何和「算力打满」区分。独立 Lab 已合入 `main`，路径为 [`labs/drill-01-thread-pool/`](../../labs/drill-01-thread-pool/)。

## 本机已验证

`./scripts/verify-all.sh` 在 JDK 21、4 核环境跑通，汇总见 `labs/prod-troubleshooting/evidence/verified/verify-summary.txt`（`PASS=14 FAIL=0`）。数字以该次运行为准，换机器会变，口述时讲形态，不背诵某一次的毫秒数。
