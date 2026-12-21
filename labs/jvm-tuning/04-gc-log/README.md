# 实验 04：GC 日志

## 目的

打出 GC 日志并练习读 Pause 行。JDK 9+ 用统一日志；JDK 8 由脚本改用 `-XX:+PrintGCDetails -Xloggc:`。

## 命令

```bash
cd labs/jvm-tuning/04-gc-log
./run.sh
```

关键参数：

JDK 9+：

```text
-Xms32m -Xmx32m -XX:+UseG1GC -Xlog:gc*:file=out/gc.log:time,uptime,level,tags
```

JDK 8：

```text
-Xms32m -Xmx32m -XX:+UseG1GC -XX:+PrintGCDetails -XX:+PrintGCDateStamps -Xloggc:out/gc.log
```

## 预期

- `out/gc.log` 非空
- 能解析到至少 1 条 Pause（JDK 9+ 为 `Pause ... ms`，JDK 8 为 `... secs`）
- 日志会出现 G1 相关信息（具体文案随 JDK 小版本可能不同）

JDK 9+ 阅读时抓住一行，例如：

```text
GC(3) Pause Young (Normal) (G1 Evacuation Pause) 18M->6M(32M) 2.1ms
```

JDK 8 对应行类似：

```text
[GC pause (G1 Evacuation Pause) (young), 0.0019346 secs]
```

以你机器上的真实日志为准。
