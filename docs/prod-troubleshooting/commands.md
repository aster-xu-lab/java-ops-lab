# 线上排查命令速查

生产上优先用已接入的监控和诊断通道。下面命令用于本实验和跳板机。`PID` 换成目标 Java 进程。

## 进程

```bash
jps -l
ps -ef | grep order-app | grep -v grep
```

本实验默认业务口 `18080`，管理口 `18082`。

## CPU

```bash
top -H -p <PID>
jstack <PID> > /tmp/jstack.txt
# 经典 HotSpot 的 jstack 把 nid 打成十六进制，需要先转换：
printf '%x\n' <nid>
grep -n 'nid=0x<hex>' /tmp/jstack.txt
# 本实验环境的 OpenJDK 21 jstack 把 nid 打成十进制，可直接：
grep -n 'nid=<nid>' /tmp/jstack.txt
```

本实验也可直接搜热点方法：

```bash
grep -n 'FaultController.cpu' /tmp/jstack.txt
```

注意：Micrometer 的 `process.cpu.usage` 是采样值，故障刚起来或刚结束时可能仍显示 `0.0`。本机验证时该指标没有跟上，CPU 证据以 `top -H` 和 jstack 为准。

## 线程

```bash
jstack <PID> > /tmp/jstack-1.txt
sleep 5
jstack <PID> > /tmp/jstack-2.txt
grep 'java.lang.Thread.State' /tmp/jstack-1.txt | sort | uniq -c | sort -rn

# 死锁
jstack -l <PID> | grep -A 30 'Java-level deadlock'

# 锁竞争
grep -c 'BLOCKED' /tmp/jstack-1.txt
```

管理口（业务线程打满时仍可访问）：

```bash
curl -s http://127.0.0.1:18082/actuator/threaddump
curl -s http://127.0.0.1:18082/actuator/metrics/tomcat.threads.busy
```

## 内存与 GC

```bash
jstat -gcutil <PID> 1000 10
jcmd <PID> GC.class_histogram | head -30
# 高峰慎用
jcmd <PID> GC.heap_dump /tmp/heap.hprof
```

本实验启动参数已带：

```text
-Xlog:gc*:file=labs/prod-troubleshooting/.run/gc-a.log:time,uptime,level,tags
-XX:+HeapDumpOnOutOfMemoryError
```

看停顿：

```bash
grep 'Pause' labs/prod-troubleshooting/.run/gc-a.log | tail
```

## 池

```bash
curl -s http://127.0.0.1:18082/actuator/metrics/hikaricp.connections.active
curl -s http://127.0.0.1:18082/actuator/metrics/hikaricp.connections.pending
curl -s http://127.0.0.1:18080/api/pool/stats
```

日志关键字：

```bash
grep -E 'RejectedExecutionException|Connection is not available|Read timed out|OutOfMemoryError' \
  labs/prod-troubleshooting/.run/order-app.log | tail
```

## 下游

```bash
curl -s 'http://127.0.0.1:18081/health'
curl -s 'http://127.0.0.1:18081/admin/delay?ms=2500'
curl -s -o /dev/null -w '%{time_total}\n' \
  'http://127.0.0.1:18080/api/order/detail?orderId=ORD-1001'
```

## 安全习惯

- dump 前看磁盘；OOM dump 可能几十 MB 到数 GB。
- 容器里确认诊断工具和运行时 JDK 大版本一致。
- 死锁进程可能无法优雅停机，本实验 `cleanup.sh` 会在等待后 `kill -9`。
