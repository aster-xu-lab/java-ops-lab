# 复现限制

写进面试材料，是为了避免把实验现象说成生产全貌。

## 能完整复现的

在本仓库 JDK 21 本地进程模式下，下列现象已实际跑通：

- CPU 热点线程定位（S01）
- 堆泄漏计数上升与小堆 `Java heap space`（S02 / S02b）
- 业务线程池拒绝、Tomcat busy 打满（S03 / S03b）
- Hikari 借连接超时（S04）
- HTTP 读超时（S05）
- 可控慢 SQL 耗时（S06 的 `/api/db/slow`）
- Java 级死锁与锁竞争（S07 / S08）
- 小堆 SerialGC 下 Full GC 与旁路接口延迟抬升（S09）
- 访问日志按 path 定界（S10）
- 两进程下的「下游共性慢」和「单实例慢」（S11）
- 缩短超时 vs 下游恢复（S12）

证据：`labs/prod-troubleshooting/evidence/verified/`。

## 只能近似、必须口头补全的

| 主题 | 实验里实际是什么 | 生产里还要查什么 |
|------|------------------|------------------|
| 慢 SQL | H2 + `SLEEP_MS`；8 万行无索引扫描只到几十毫秒 | MySQL 慢日志、`EXPLAIN`、锁等待、统计信息、磁盘 |
| 连接池 | 进程内 H2，池大小故意设为 2 | 真实最大连接、泄漏检测、事务未提交 |
| 下游 | 本机 HTTP mock，可改 delay | 真实超时分层、重试风暴、DNS、连接池打满 |
| 集群 | 两个端口 + 响应头区分实例 | 负载均衡、健康检查、滚动发布、跨 AZ |
| 监控 | Actuator metrics + 日志 | 公司现有 Prometheus/Grafana/APM |
| GC | 为观察抖动使用 SerialGC + 96m | 生产常见 G1/ZGC，要用该环境自己的 GC 日志 |
| CPU 指标 | `top -H` 可靠；`process.cpu.usage` 本次采样为 0 | 以机器监控和持续采样为准 |

## 明确没做的

- 真实 MySQL / Redis / MQ
- Docker / Kubernetes（本验证环境无 Docker）
- MAT 分析 heap dump
- Metaspace OOM、直接内存、文件句柄耗尽、磁盘满
- 网络分区、丢包
- 修改线程池打满 Lab（`labs/drill-01-thread-pool/`）

## 数字怎么用

验证报告里的毫秒、次数、百分比只证明「这次跑出来了」。简历和面试里描述形态与方法，不把某一次实验的 QPS 或 P99 写成生产收益。
