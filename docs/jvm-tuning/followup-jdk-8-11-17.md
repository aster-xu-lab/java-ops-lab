# 补充验证：JDK 8 / 11 / 17 复跑

日期：2026-12-21（Asia/Shanghai）  
原实验脚本未改。JDK 11 / 17 直接跑 `labs/jvm-tuning/scripts/run-all.sh`。JDK 8 原脚本不能完整通过，另用 JDK 8 口径补跑。

> 后续变更：原脚本已改成 JDK 8 与 JDK 9+ 都能跑，并增加实验 10。见 [`jdk8-and-low-pause-gc.md`](./jdk8-and-low-pause-gc.md)。下文保留当时「原脚本未改」的记录。

## 安装结果

| JDK | 版本 | 原 `run-all.sh` |
|-----|------|-----------------|
| 17 | OpenJDK 17.0.21.1 | 9 个实验全部 PASS |
| 11 | OpenJDK 11.0.33.1 | 9 个实验全部 PASS |
| 8 | OpenJDK 1.8.0_514 | 01 / 02 / 03 / 09 PASS；04 / 05 / 06 / 07 / 08 失败 |

证据：[`labs/jvm-tuning/evidence/followup/`](../../labs/jvm-tuning/evidence/followup/)

## JDK 11 / 17 当次数字

只代表这一次机器，不能当收集器排名。

JDK 17：

- 04：`pause_count=14`
- 05：serial `wall_ms=125 pause_count=76`；parallel `118 / 106`；g1 `94 / 39`
- 06：cpu `YGC=0`；gc `YGC=6976`
- 08：baseline `pause_count=46`；candidate `15`；rollback `42`

JDK 11：

- 04：`pause_count=22`，并出现 Full pause 行
- 05：serial `133 / 76`；parallel `130 / 83`；g1 `96 / 39`
- 06：cpu `YGC=0`；gc `YGC=6240`
- 08：baseline `41`；candidate `15`；rollback `40`

## JDK 8 原脚本为何失败

- 04 / 05 / 08 使用 `-Xlog:gc*`，JDK 8 报 `Unrecognized option`
- 06 / 07 源码使用 `ProcessHandle`（06 还有 `Thread.onSpinWait`），JDK 8 编译失败

失败摘录：[`jdk8-original-failures.txt`](../../labs/jvm-tuning/evidence/followup/jdk8-original-failures.txt)

原脚本按 JDK 21 编写，这次没有改它们去迁就 JDK 8。

## JDK 8 口径补跑

命令：

```bash
export JAVA_HOME=/usr/lib/jvm/java-8-openjdk-amd64
./labs/jvm-tuning/scripts/jdk8-followup.sh
```

辅助类在 `labs/jvm-tuning/followup/jdk8/`，只为 JDK 8 打印 PID，不替换原实验。

当次结果：全部 PASS。

- GC 日志样例：`[GC pause (G1 Evacuation Pause) (young), 0.0019346 secs]`，`jdk8_pause_lines=12`
- 05：serial `wall_ms=172`；parallel `206`；g1 `170`
- 06：cpu `YGC=0`；gc `YGC=6063`
- 07：`jcmd GC.heap_info` 出现 `garbage-first heap`；`jmap -histo` 第一名 `[B`
- 08：baseline `pause_lines=41`；candidate `16`；rollback `40`

完整输出：[`jdk8-followup.txt`](../../labs/jvm-tuning/evidence/followup/jdk8-followup.txt)

## 仍未验证

- CMS（需特定 JDK 8 组合，本次未单独打开）
- ZGC / Shenandoah 停顿对比
- 容器 limit 下的多版本对照
