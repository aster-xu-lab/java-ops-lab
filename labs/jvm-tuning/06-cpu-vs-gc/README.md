# 实验 06：CPU 高 vs 频繁 GC

## 目的

两种忙法要分开：

- `cpu`：循环计算，堆给到 128m，YGC 应很少
- `gc`：32KiB 对象不停分配并丢弃，堆仅 16m，YGC 应明显增加

线上「CPU 高」时，先用 `jstat -gcutil` 看 YGC/FGC 是否在涨，再用 `top -H` 看是业务线程还是 GC 线程。

## 命令

```bash
cd labs/jvm-tuning/06-cpu-vs-gc
./run.sh
```

## 预期

- GC 模式的 YGC 高于 CPU 模式
- CPU 模式进程 CPU tick 有增长
- 各模式留下 `out/*-jstat.txt`
