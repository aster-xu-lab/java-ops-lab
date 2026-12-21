# 实验 10：G1 与 ZGC / Shenandoah 停顿对比

## 目的

同一负载、同一堆（128m），先跑 G1，再探测当前 JDK 能否启动 ZGC、Shenandoah。能启动就记下墙钟和 Pause 统计；不能启动就把探测失败写进 `out/limits.txt`。

这是对照方法，不是收集器排行榜。ZGC / Shenandoah 的 Pause 行和 G1 的 Young/Mixed 不是同一类事件，`pause_max_ms` 只能说明「这次日志里最长的一条 Pause」，不能直接说谁更适合生产。

## 命令

```bash
cd labs/jvm-tuning/10-low-pause-gc
./run.sh
```

## 预期

- G1 必须跑完并解析到至少 1 条 Pause
- 若当前 JDK 支持 ZGC 或 Shenandoah，对应收集器也要跑完并解析到 Pause
- 若都不支持（例如本仓库验证过的 OpenJDK 8），脚本仍 `PASS`，并打印 `SKIP` 与限制说明

JDK 8 请用 PrintGCDetails 口径，由 `scripts/common.sh` 自动选择，不要手写 `-Xlog`。
