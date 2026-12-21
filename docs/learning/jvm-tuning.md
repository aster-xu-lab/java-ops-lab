# JVM 调优模块 — 学习留痕与简历表述

- 日期：2026-12-21（Asia/Shanghai）
- 仓库：`aster-xu-lab/java-ops-lab`
- 分支：`cursor/jvm-tuning-module-7b74`
- PR：https://github.com/aster-xu-lab/java-ops-lab/pull/3（已合并，merge commit `9cc42ca`）
- 基线：`main`

## 已验证事实

在 `main` 上新增完整「JVM 调优」面试模块：

- 中文讲义：`docs/jvm-tuning/lecture.md`
- 面试题（含追问）：`docs/jvm-tuning/interview.md`
- 口述清单：`docs/jvm-tuning/checklist.md`
- 9 个可本地跑的实验：`labs/jvm-tuning/`

覆盖：运行时内存、类加载与对象、GC 算法与收集器选型、GC 日志、堆与元空间、直接内存、OOM 类型、停顿与吞吐、CPU 高与频繁 GC 的区分、诊断命令、调参依据与回滚。

### 验证环境

- OpenJDK 21.0.13
- 默认收集器 G1（GC 日志出现 `Using G1`）
- 命令：`cd labs/jvm-tuning && ./scripts/run-all.sh`
- 结果：9 个实验全部 `PASS`，脚本打印 `run-all: 全部通过`

数字只对当次运行有效，复跑会变。不把这些毫秒数写成生产 SLA。

### 当次实测摘要

完整摘录：`labs/jvm-tuning/evidence/run-all-20261221.txt`

| 实验 | 当次观察到的现象 |
|------|------------------|
| 01 堆溢出 | `-Xms32m -Xmx32m` 下出现 `Java heap space`，并生成 heap dump（脚本验证后删除） |
| 02 元空间 | `MaxMetaspaceSize=16m`，ClassLoader 握住不放，`loaded_loaders=2652` 时 `OutOfMemoryError: Metaspace` |
| 03 直接内存 | `MaxDirectMemorySize=16m`，报 `Cannot reserve 4194304 bytes of direct buffer memory (allocated: 16777216, limit: 16777216)` |
| 04 GC 日志 | 样例行：`GC(0) Pause Young (Normal) (G1 Evacuation Pause) 13M->4M(32M) 2.115ms`；解析到 pause_count=14 |
| 05 停顿对比 | 同一 64m 堆、同一负载：Serial wall_ms=154 / Parallel 133 / G1 106。只说明对照方法，不排名收集器 |
| 06 CPU vs GC | CPU 模式采样窗口 YGC=0；GC 模式 YGC 从 1982 升到 8042 |
| 07 诊断命令 | 对存活进程跑通 jstat / jcmd / jmap；histo 第一名是 `[B` |
| 08 调参回滚 | 基线 32m：pause_count=49；只把堆改到 96m：pause_count=15，但 wall_ms 从 63 到 74；回滚后 pause_count 回到 49 |
| 09 栈溢出 | `-Xss256k` 下 `StackOverflowError`，当次 depth=2885 |

实验 08：加大堆后 Pause 次数下降，墙钟却变长。调参必须同时看停顿和业务耗时，不能只报一个指标。

### 已验证条目

- 9 个实验在 OpenJDK 21 上按 README 命令跑通
- 堆 / 元空间 / 直接内存三类 OOM 文案
- JDK 9+ 统一 GC 日志可读、可解析 Pause
- Serial / Parallel / G1 能在同一负载下跑完
- `jstat -gcutil` 能区分「几乎不 GC 的计算」和「YGC 持续上涨」
- 基线 → 改堆 → 回滚 三轮可重复执行

## 未验证

- 未在 JDK 8 / 11 / 17 上复跑
- 未做生产流量、真实服务、容器 limit 下的压测
- 未复现 `unable to create native thread`（依赖 ulimit / pid 上限，容易打挂环境）
- 未做 heap dump 后的 MAT 支配树分析
- 未对比 ZGC / Shenandoah 的停顿（验证环境可以启动这两种收集器，但本次对比实验只跑了 Serial / Parallel / G1）
- 未验证 CMS（JDK 21 已移除）
- 实验 05、08 的毫秒数未做多轮统计，不能当性能结论

## 简历表述（未夸大）

可写：

- 在个人实验仓库 `java-ops-lab` 搭建 JVM 调优面试模块，覆盖运行时内存、类加载、G1/分代回收、GC 日志、堆/元空间/直接内存、OOM 分型与诊断命令。
- 用 OpenJDK 21 本地复现 `Java heap space`、`Metaspace`、`direct buffer memory` 与 `StackOverflowError`，并用统一 GC 日志和 `jstat -gcutil` 区分计算密集与频繁 Young GC。
- 按「基线参数 → 单变量调整 → 回滚复测」做堆大小对照，记录 Pause 次数与墙钟时间，避免只凭经验改参。

不要写：

- 「线上将 GC 停顿降低 xx%」
- 「主导某生产系统 JVM 调优并提升吞吐」
- 任何未在本次实验或真实项目中核对过的 QPS / P99 / 机器规格

若面试被追问数字，只引用当次实验记录，并说明是本地微基准，不是生产数据。

## 相关路径

- 模块说明：`docs/jvm-tuning/README.md`
- 实验说明：`labs/jvm-tuning/README.md`
- 当次实测摘录：`labs/jvm-tuning/evidence/run-all-20261221.txt`
