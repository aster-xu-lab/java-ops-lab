# JDK 8 原脚本、ZGC / Shenandoah 对比、MAT 桌面界面

日期：2026-12-21（Asia/Shanghai）  
范围：改 `labs/jvm-tuning` 原实验脚本，使 JDK 8 与 JDK 9+ 都能跑；在本机支持时补 G1 与 ZGC / Shenandoah 停顿对照；MAT 按实际图形环境记录。

此前 [`followup-jdk-8-11-17.md`](./followup-jdk-8-11-17.md) 记录的是「原脚本未改、JDK 8 另跑补充脚本」。这次把原脚本改成双版本口径。

## 脚本怎么兼容 JDK 8

| 原先卡在 JDK 8 的点 | 现在的做法 |
|---------------------|------------|
| 04 / 05 / 08 使用 `-Xlog:gc*` | `scripts/common.sh` 看主版本：JDK 8 用 `-XX:+PrintGCDetails -XX:+PrintGCDateStamps -Xloggc:`，JDK 9+ 仍用统一日志 |
| 06 / 07 使用 `ProcessHandle`、`Thread.onSpinWait` | 改为 `RuntimeMXBean` 取 PID，去掉 `onSpinWait` |
| 07 依赖默认 G1 才能看到 `garbage-first heap` | 启动时显式加 `-XX:+UseG1GC`（JDK 8 默认是 Parallel） |
| Pause 解析只认 `Pause ... ms` | 同时解析 JDK 8 的 `..., 0.0012345 secs`，Serial / Parallel 取 `[Times:` 前最后一个 secs |

命令不变：

```bash
cd labs/jvm-tuning
./scripts/run-all.sh
```

JDK 8 示例：

```bash
export JAVA_HOME=/usr/lib/jvm/java-8-openjdk-amd64
export PATH="$JAVA_HOME/bin:$PATH"
./scripts/run-all.sh
```

## 本机验证

| JDK | 版本 | `run-all.sh` |
|-----|------|----------------|
| 8 | OpenJDK 1.8.0_514 | 01～10 全部 PASS |
| 21 | OpenJDK 21.0.13 | 01～10 全部 PASS |

证据：[`labs/jvm-tuning/evidence/jdk8-gc-compare/`](../../labs/jvm-tuning/evidence/jdk8-gc-compare/)

数字只代表当次机器，复跑会变。

### JDK 8 当次摘要

- 04：`gc_log_style=jdk8`，`pause_count=12`，样例行形态为 `[GC pause (G1 Evacuation Pause) (young), 0.00xxxxx secs]`
- 05：serial `wall_ms=145 pause_count=74`；parallel `182 / 106`；g1 `144 / 39`
- 06：cpu `YGC=0`；gc `YGC=7688`
- 08：baseline `pause_count=45`；candidate `16`；rollback `45`
- 10：G1 `wall_ms=212 pause_count=19 pause_max_ms=1.936`；ZGC / Shenandoah 探测失败，脚本打印 SKIP

### JDK 21 当次摘要

- 04：`gc_log_style=unified`，`pause_count=29`
- 05：serial `140 / 76`；parallel `124 / 79`；g1 `141 / 39`
- 06：cpu `YGC=0`；gc `YGC=8112`
- 08：baseline `49`；candidate `15`；rollback `49`
- 10：见下一节

JDK 11 / 17 这次没有重装复跑。脚本仍按主版本 ≥ 9 走统一日志，与改之前的 JDK 11 / 17 路径相同。

## 实验 10：G1 与 ZGC / Shenandoah

同一负载、128m 堆。能启动的收集器才跑。

### OpenJDK 21：三种都跑完

当次：

| 收集器 | wall_ms | pause_count | pause_sum_ms | pause_max_ms |
|--------|---------|-------------|--------------|--------------|
| G1 | 163 | 19 | 14.405 | 1.659 |
| ZGC | 245 | 36 | 0.379 | 0.045 |
| Shenandoah | 3884 | 48 | 2.185 | 0.215 |

读这些数时要注意：

- ZGC 日志里的 Pause 是 `Pause Mark Start` / `Pause Mark End` / `Pause Relocate Start` 这类短停顿，和 G1 的 Young Evacuation 不是同一类事件。
- Shenandoah 当次 `pause_max_ms=0.215`，但 `wall_ms=3884`，明显高于 G1 / ZGC。小堆分配微基准上，墙钟和单次 Pause 可以朝不同方向走。
- 不要把上表写成「某收集器生产环境一定更快」。

ZGC 当次日志开头有 `Using legacy single-generation mode`。这是 JDK 21 默认 `-XX:+UseZGC` 的表现，没有另开 `-XX:+ZGenerational`。

### OpenJDK 8：写明限制

本机 OpenJDK 8u514：

- `java -XX:+UseZGC -version` → `Unrecognized VM option 'UseZGC'`
- `java -XX:+UseShenandoahGC -version` → `Unrecognized VM option 'UseShenandoahGC'`

Ubuntu 这份 JDK 8 没有 ZGC，也没有 Shenandoah。实验 10 在 JDK 8 上只跑 G1，并记录 SKIP。CMS 在这台 JDK 8 上可以启动（`-XX:+UseConcMarkSweepGC -version` 成功），这次没有把 CMS 纳入实验 10。

## MAT 桌面界面

本环境有图形界面：`DISPLAY=:1`，TigerVNC + XFCE。因此这次打开了 MAT 桌面程序，没有只做 headless。

做法：

1. 下载 Eclipse MAT 1.17.0 linux gtk x86_64
2. 用与实验 01 同类的 `jvmlab.HeapOom`、`-Xmx32m` 生成 dump，文件长度 `19,333,025` 字节
3. 启动 `MemoryAnalyzer`，窗口标题 `Eclipse Memory Analyzer`
4. File → Open Heap Dump，打开该文件
5. Getting Started 里跑 Leak Suspects Report
6. Overview → Actions → Dominator Tree

当次 GUI 看到：

- Overview：Size `16 MB`，Classes `589`，Objects `26.1k`，Class Loader `4`
- Biggest Objects：`class jvmlab.HeapOom @ 0xffc00000`，Shallow Size `8 B`，Retained Size `15 MB`
- Leak Suspects 饼图 Total `16 MB`；报告正文：`jvmlab.HeapOom` 占 `15,729,312` 字节（`93.78%`）
- Dominator Tree 第一行：`class jvmlab.HeapOom @ 0xffc00000`，Shallow Heap `8`，Retained Heap `15,729,312`，Percentage `93.78%`；Total `9,068 entries`

第一次打开 Leak Suspects 时，本机还没有 WebKit，GUI 报错：

```text
Failed to create a browser because of: No more handles because there is no underlying browser available.
Please ensure that WebKit with its GTK 3.x/4.x bindings is installed.
```

随后安装 `libwebkit2gtk-4.1-0`，重启 MAT，Leak Suspects HTML 报告才能在窗口里显示。Dominator Tree 是表格视图，不依赖这块浏览器。

dump 与 MAT 安装目录不入库。

## 仍未验证

- JDK 11 / 17 在改脚本后的复跑
- 分代 ZGC（`-XX:+ZGenerational`）
- CMS 与 G1 的停顿对照
- 生产流量、容器 limit 下的收集器对比
- 更大生产 dump 的 MAT 分析
