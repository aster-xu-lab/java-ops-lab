# JVM 调优实验

本目录是可本地跑的 JVM 实验，对应讲义 [`docs/jvm-tuning/`](../../docs/jvm-tuning/README.md)。

环境：完整 JDK。原脚本按主版本自动选择 GC 日志参数，已在 OpenJDK 8 与 OpenJDK 21 上跑通。不需要 Maven。每个实验目录有 `run.sh`，成功打印 `PASS`。

## 一键跑全部

```bash
cd labs/jvm-tuning
chmod +x scripts/*.sh */run.sh
./scripts/run-all.sh
```

指定 JDK 8：

```bash
export JAVA_HOME=/usr/lib/jvm/java-8-openjdk-amd64
export PATH="$JAVA_HOME/bin:$PATH"
./scripts/run-all.sh
```

单实验：

```bash
./01-heap-oom/run.sh
```

## 实验列表

| 编号 | 目录 | 覆盖点 |
|------|------|--------|
| 01 | `01-heap-oom` | 堆溢出、HeapDumpOnOutOfMemoryError |
| 02 | `02-metaspace` | 类加载、ClassLoader 泄漏、元空间 |
| 03 | `03-direct-memory` | 直接内存 |
| 04 | `04-gc-log` | GC 日志阅读（JDK 8 用 PrintGCDetails，JDK 9+ 用统一日志） |
| 05 | `05-pause-throughput` | Serial / Parallel / G1 停顿与墙钟 |
| 06 | `06-cpu-vs-gc` | CPU 高与频繁 GC 的区分 |
| 07 | `07-diag-commands` | jps / jstat / jcmd / jmap |
| 08 | `08-tune-rollback` | 单变量调参与回滚 |
| 09 | `09-stack-overflow` | StackOverflowError 与 OOM 的区分 |
| 10 | `10-low-pause-gc` | G1 与 ZGC / Shenandoah；当前 JDK 不支持则记录限制 |

实验使用很小的堆和元空间，避免把开发机内存打满。数字只对当次运行有效，讲义里不把未复测的生产指标写成事实。

产物在各实验的 `out/`，已加入 `.gitignore`。

JDK 8 / 21 对照与 MAT 桌面界面记录见 [`docs/jvm-tuning/jdk8-and-low-pause-gc.md`](../../docs/jvm-tuning/jdk8-and-low-pause-gc.md)。  
一次完整跑通的摘要（数字会随机器变化）见 [`evidence/run-all-20261221.txt`](./evidence/run-all-20261221.txt)。  
JDK 8 / 21 当次摘要见 [`evidence/jdk8-gc-compare/`](./evidence/jdk8-gc-compare/)。

`scripts/jdk8-followup.sh` 是改脚本之前的 JDK 8 补充口径，现在原 `run-all.sh` 已能在 JDK 8 上通过。
