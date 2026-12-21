# 实验 01：堆溢出

## 目的

看到 `Java heap space`，并确认 `-XX:+HeapDumpOnOutOfMemoryError` 会落盘。对象一直被静态集合握住，GC 回收不了。

## 命令

```bash
cd labs/jvm-tuning/01-heap-oom
./run.sh
```

等价手工命令：

```bash
javac -encoding UTF-8 -d out/classes src/jvmlab/HeapOom.java
java -Xms32m -Xmx32m -XX:+HeapDumpOnOutOfMemoryError -XX:HeapDumpPath=out/heap.hprof \
  -cp out/classes jvmlab.HeapOom 1
```

## 预期

- 进程以非 0 退出
- 标准错误含 `java.lang.OutOfMemoryError: Java heap space`
- 曾生成 heap dump（脚本验证后删除，避免把 dump 提交进仓库）

## 和调优的关系

先确认是「堆真的不够 / 泄漏」，再决定加大 `-Xmx` 还是查引用链。盲目加堆可能只推迟 OOM。
