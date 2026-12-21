# 学习留痕：线上排查面试模块

- 日期：2026-12-21（Asia/Shanghai）
- 仓库：`aster-xu-lab/java-ops-lab`
- 分支：`cursor/prod-troubleshooting-module-4eb9`
- PR：https://github.com/aster-xu-lab/java-ops-lab/pull/4（已合并，merge commit `a019404`）
- 实验目录：`labs/prod-troubleshooting/`
- 文档目录：`docs/prod-troubleshooting/`

S03b 只复用「慢下游占满 Tomcat 线程」的思路，本模块自带 inventory-mock。

## 已验证事实

1. 从 `main` 拉出新分支，落地一套可本地跑的故障注入应用：CPU、堆泄漏/OOM、业务线程池、Tomcat 线程、Hikari 连接池、下游超时、慢 SQL、死锁、锁竞争、GC 抖动、日志定界、双实例对照、超时止血。
2. 写了中文方法论、场景手册、命令速查、16 道主问题及追问答案、复现限制。
3. 在 JDK 21、4 核环境执行 `./scripts/verify-all.sh`，14 项检查全部 PASS。
4. 过程中修过两处实验缺陷：死锁后进程无法优雅停机，导致后续场景起不来；默认 G1 小堆上 Young GC 很多但旁路接口几乎不抖，改为 SerialGC + 96m 才把 Full GC 停顿和接口 P99 对齐。

验证汇总：`labs/prod-troubleshooting/evidence/verified/verify-summary.txt` → `PASS=14 FAIL=0`。  
完整报告：`labs/prod-troubleshooting/evidence/verified/verify-report.txt`。

| 场景 | 本次实际看到的证据 |
|------|-------------------|
| S01 CPU | `top -H` 热点 `http-nio` 约 97% CPU；jstack 在 `FaultController.cpu`，线程 `cpu=3395ms elapsed=5.23s`。同一次 `process.cpu.usage=0.0`，不能单信该指标 |
| S02 泄漏 | 8×8MB 后 `leakBytes=67108864`；histo 第一名 `[B` |
| S02b OOM | `-Xmx64m` 下出现 `OutOfMemoryError: Java heap space`；dump 约 87MB，验证后删除 dump，只留体积记录 |
| S03 业务池 | `bizActive=2`，`bizQueue=4`，`RejectedExecutionException` 计数 2149 |
| S03b Tomcat | `tomcat.threads.busy=10.0`；栈经 `RestTemplate` → `NioSocketImpl` / `Net.poll` |
| S04 连接池 | Hikari `active=2.0`，`pending=6.0`；日志 `Connection is not available, request timed out after 2000ms (total=2, active=2, idle=0, waiting=4)` |
| S05 下游超时 | delay 2.5s 时详情 HTTP 200、约 2.5s；delay 9s 时约 8.0s 后 504，`Read timed out` |
| S06 慢 SQL | 索引查询 `elapsedMs=9`，LIKE 扫描 `49`，可控慢 SQL `801`。扫描差距小，不能当成生产大表结论 |
| S07 死锁 | jstack 打印 `Found one Java-level deadlock`，线程互相等待 `FaultController.deadlock` |
| S08 锁竞争 | `BLOCKED=9`，无 deadlock 关键字；12 并发平均约 2124ms，请求仍返回 200 |
| S09 GC | SerialGC 96m：旁路 `/api/ok` 基线 P99 约 2.1ms，加压后 P99 约 319.5ms、max 约 354.3ms；GC 日志连续 `Pause Full` 约 80～108ms；`FGC=105`，`FGCT=8.798` |
| S10 定界 | access 日志区分 `/api/scope/fast` 2ms 与 `/api/scope/slow` 602ms，带 trace 与 `inst=a` |
| S11 集群 | 共享下游 delay 1200ms 时 A 详情 1.307s、B 1.276s；只打 A 时 `/api/ok` 平均 A 637.8ms、B 3.6ms |
| S12 止血根治 | 下游慢时详情 `elapsedMs=2504`；`fastFail=true` 约 406ms 返回 504；下游恢复后 `elapsedMs=15` |

上述毫秒数只对当次本地实验有效，不是线上收益。

## 未验证 / 限制

- 无真实 MySQL 慢日志与锁等待、无 Redis、无 Docker/K8s、无公司 APM。
- 未用 MAT 打开 heap dump。
- 未复现 Metaspace / 直接内存 / 磁盘满 / 句柄耗尽。
- `process.cpu.usage` 本次没有跟上 CPU 故障窗口。
- H2 全表扫描只有几十毫秒，慢 SQL 的稳定证据来自可控 `SLEEP_MS`。

## 简历表述（仅使用已验证事实）

下面这段只覆盖已完成、已本地验证的工作：

> 在 java-ops-lab 中实现 Java 线上排查实验与面试材料。用 Spring Boot 注入 CPU 热点、堆泄漏与 OOM、业务/Tomcat 线程池饱和、Hikari 连接池耗尽、下游读超时、慢 SQL、死锁与锁竞争、GC 停顿等故障；用 jstack、jstat、GC 日志、线程/连接池指标和访问日志做交叉验证。整理定界顺序、单实例与集群差异、止血与根治，以及带追问的面试问答。本地一键脚本完成 14 项场景检查。

可补充的技能关键词：线上排查、jstack、线程池、HikariCP、慢 SQL、死锁、GC 日志、故障定界。

不要写：未发生的生产故障处理、未测量的 P99 下降比例、未接入的 Prometheus/K8s 集群治理成果。

## 相关路径

- 模块说明：`docs/prod-troubleshooting/README.md`
- 实验说明：`labs/prod-troubleshooting/README.md`
- 验证汇总：`labs/prod-troubleshooting/evidence/verified/verify-summary.txt`
- 完整报告：`labs/prod-troubleshooting/evidence/verified/verify-report.txt`
