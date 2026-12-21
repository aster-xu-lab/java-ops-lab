# 实验 04：GC 日志

## 目的

用 JDK 9+ 统一日志打出 GC，练习读 Pause 行：类型、回收前后大小、耗时。

## 命令

```bash
cd labs/jvm-tuning/04-gc-log
./run.sh
```

关键参数：

```text
-Xms32m -Xmx32m -Xlog:gc*:file=out/gc.log:time,uptime,level,tags
```

## 预期

- `out/gc.log` 非空
- 能解析到至少 1 条 `Pause ... ms`
- 默认收集器为 G1 时，日志会出现 G1 相关初始化信息（具体文案随 JDK 小版本可能不同）

阅读时抓住一行，例如：

```text
GC(3) Pause Young (Normal) (G1 Evacuation Pause) 18M->6M(32M) 2.1ms
```

含义：第 3 次 GC、Young、回收前 18M、回收后 6M、当前堆容量 32M、这次停顿约 2.1ms。以你机器上的真实日志为准。
