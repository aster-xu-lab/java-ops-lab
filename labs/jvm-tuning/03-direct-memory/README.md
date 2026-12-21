# 实验 03：直接内存

## 目的

`ByteBuffer.allocateDirect` 走堆外。堆看起来还宽裕，进程仍可能因直接内存触顶。

## 命令

```bash
cd labs/jvm-tuning/03-direct-memory
./run.sh
```

关键参数：`-XX:MaxDirectMemorySize=16m`。

## 预期

- 输出含 `direct buffer memory`（JDK 21 常见完整句是 `Cannot reserve ... bytes of direct buffer memory`）

## 和调优的关系

NIO、Netty、部分压缩/编解码库会吃直接内存。RSS 高但 heap 不高时，把直接内存、元空间、线程栈、Code Cache 一起算进容器 limit。
