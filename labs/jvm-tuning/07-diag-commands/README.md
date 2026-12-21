# 实验 07：常用诊断命令

## 目的

对一个故意握住约 12MiB 堆的存活进程，跑一组低风险命令：`jps`、`jstat`、`jcmd VM.flags`、`GC.heap_info`、`VM.native_memory`、`Thread.print`、`jmap -histo`。

本实验**不**做 heap dump。dump 会停顿，磁盘也要留空。

## 命令

```bash
cd labs/jvm-tuning/07-diag-commands
./run.sh
```

启动参数含 `-XX:NativeMemoryTracking=summary`，否则 `VM.native_memory` 会提示未开启。NMT 本身有开销，生产默认通常不开，需要时对可重启实例评估后再开。

## 预期

`out/diag.txt` 能看到：

- `jstat -gcutil` 表头
- G1 的 `garbage-first heap`（脚本显式加了 `-XX:+UseG1GC`，避免 JDK 8 默认 Parallel 对不上这句）
- Native Memory Tracking 摘要
- 线程打印里出现业务类
- histo 里出现 `[B`（即 `byte[]`）
