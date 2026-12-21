# 场景手册

每个场景按同一结构写：现象、先排除什么、步骤、命令、预期、本机证据、止血与根治、限制。

实验入口：`labs/prod-troubleshooting/`。先 `./scripts/start.sh`。一键复核：`./scripts/verify-all.sh`。

本机证据目录：`labs/prod-troubleshooting/evidence/verified/`。下列数字来自 2026-12-21 这次 JDK 21 验证，换机器会变。

---

## S01 CPU 高

**现象**：接口变慢或超时，机器 CPU 高，load 上升。本实验用 `/api/fault/cpu` 让 Tomcat 线程做运算，不 sleep。

**先排除**：是用户态 Java 线程在烧 CPU，还是 GC 线程、压缩、宿主机邻居在抢。

**步骤**：

1. `top` 看进程 CPU，再 `top -H -p <PID>` 看是哪几条线程。
2. 用热点 nid 到 jstack 里对栈。经典 jstack 的 nid 是十六进制，要先 `printf '%x'`；本实验这台 OpenJDK 21 打出来的 nid 是十进制，可直接搜。
3. 连续两次 jstack，确认热点方法还在。
4. 若热点在 `GC task` / `Gang worker`，转到 S09，不要当业务死循环。

**命令**：

```bash
curl -s 'http://127.0.0.1:18080/api/fault/cpu?ms=800' >/dev/null &
# 另开终端
PID=$(jps -l | awk '/order-app/{print $1; exit}')
top -H -p "$PID"
jstack "$PID" | grep -A 8 FaultController.cpu
```

**预期**：`http-nio-*-exec-*` 为 `RUNNABLE`，栈顶在 `FaultController.cpu`。`top -H` 里对应线程 CPU 接近单核打满。

**本机证据**：4 并发打 CPU 接口，平均耗时约 805ms；`top -H` 见到 `http-nio` 线程约 97% CPU；jstack 中 `cpu=3395ms elapsed=5.23s` 且栈在 `FaultController.cpu`。同一次采样里 `process.cpu.usage` 仍为 `0.0`，说明不能只信这一条 Micrometer 指标。

**止血**：限流该热点接口、扩容、必要时摘流。  
**根治**：消灭热点循环、把重计算移出请求线程、加缓存或异步。

---

## S02 内存泄漏 / S02b 堆 OOM

**现象**：堆使用缓慢爬升，Young GC 回收不掉，最终 Full GC 频繁或 `OutOfMemoryError`。接口可能先变慢，再大面积 500。

**先排除**：是流量把合法缓存撑大，还是无上限集合 / ThreadLocal / 未关闭的流。本实验 `LeakStore` 把 `byte[]` 挂在静态 `ArrayList` 上。

**步骤**：

1. `jstat -gcutil` 看 `O` 是否单边上行、FGC 是否增加。
2. `jcmd <PID> GC.class_histogram` 看哪类对象占字节最多。泄漏常见 `[B`、业务 DTO、缓存 Entry。
3. 有泄漏嫌疑再 dump。生产选低峰或摘流实例。
4. 用 MAT / jhat 看 GC Root。本环境没有 MAT，histo + 业务接口给出的 `leakBytes` 作为替代证据。

**命令**：

```bash
curl -s http://127.0.0.1:18080/api/instance
for i in 1 2 3 4 5 6 7 8; do curl -s 'http://127.0.0.1:18080/api/fault/leak?mb=8'; echo; done
curl -s http://127.0.0.1:18080/api/instance
jstat -gcutil <PID>
jcmd <PID> GC.class_histogram | head
```

小堆 OOM（会把进程打挂，verify 脚本单独拉起 `-Xmx64m`）：

```bash
# 见 scripts/verify-all.sh 的 S02b 段
grep OutOfMemoryError labs/prod-troubleshooting/.run/oom.log
```

**预期**：`leakBytes` 按每次 8MB 增加；histo 中 `[B` 字节数明显上升。小堆继续 leak 后日志出现 `Java heap space`，并可能留下 heap dump。

**本机证据**：8 次 × 8MB 后 `leakBytes=67108864`，`heapUsedBytes` 从约 221MB 升到约 297MB。`-Xmx64m` 进程在第 2 次 leak 返回 500，日志有 `OutOfMemoryError: Java heap space`，dump 约 87MB（验证后已删 dump，只留体积记录 `s02b-heapdump-size.txt`）。histo 第一名是 `[B`，约 82MB（含 H2 页和泄漏数组）。

**止血**：重启或摘流；临时加大堆只能推迟 OOM。  
**根治**：给缓存上限和淘汰；ThreadLocal 在线程池场景必须 `remove`；修泄漏点。

**限制**：没有演示 Metaspace OOM、直接内存 OOM、容器被 OOM Killer 杀掉。那些要另做，不能用这次堆 OOM 代替。

---

## S03 业务线程池打满

**现象**：部分接口 503 或排队，日志 `RejectedExecutionException`。CPU 不一定高。

**和 S03b 的区别**：S03 拒绝发生在业务池 `biz-pool`（core=max=2，队列 4，AbortPolicy）。Tomcat 线程在 `Future.get` 上等待；池和队列都满后直接拒绝。

**步骤**：

1. 看 `/api/pool/stats` 的 `bizActive` / `bizQueue`。
2. 日志搜 `RejectedExecutionException`。
3. jstack 看 `biz-pool-*` 是否都在干活，Tomcat 线程是否在等这个池。

**命令**：

```bash
# 并发打满
for i in $(seq 1 16); do curl -s -o /dev/null -w '%{http_code}\n' \
  'http://127.0.0.1:18080/api/pool/biz?workMs=1500' & done; wait
curl -s http://127.0.0.1:18080/api/pool/stats
grep RejectedExecutionException labs/prod-troubleshooting/.run/order-app.log | tail
```

**预期**：`bizActive=2`，`bizQueue=4`，多余请求 503。

**本机证据**：压测 `ok=18`，`fail_or_non200=2149`，日志拒绝次数 2149；抽样时 `bizActive=2`，`bizQueue=4`。

**止血**：限流、丢弃非核心任务、短时加大队列要非常谨慎。  
**根治**：按下游容量定池大小；拒绝策略要可观测；不要无界队列把内存拖死。

---

## S03b Tomcat 工作线程被慢下游占满

**现象**：详情接口 P99 到秒级，CPU 不必高，Tomcat `busy ≈ max`。思路对齐演练 01 与 `labs/drill-01-thread-pool/`，本模块独立实现。

**步骤**：

1. 确认下游 RT：`curl` 库存或看 delay。
2. 管理口看 `tomcat.threads.busy`。
3. jstack：工作线程停在 `RestTemplate` → `NioSocketImpl` / `Net.poll`。现代 JDK 上阻塞读常见 `RUNNABLE`，不要只筛 `TIMED_WAITING`。

**命令**：

```bash
curl -s 'http://127.0.0.1:18081/admin/delay?ms=2500'
# 并发 > tomcat max(10)
curl -s http://127.0.0.1:18082/actuator/metrics/tomcat.threads.busy
jstack <PID> | grep -E 'RestTemplate|NioSocketImpl|Net.poll' | head
```

**预期**：busy 接近 10；单次详情 ≥2.5s；CPU 可以不高。

**本机证据**：`tomcat.threads.busy=10.0`；压测 60 次全 200，平均约 4656ms（含排队）；栈摘录见 `s03b-jstack-excerpt.txt`。

**止血**：缩短读超时、降级库存、限流。加大 Tomcat 线程会把压力转给下游。  
**根治**：下游治理、隔离线程池、超时 + 熔断、饱和度告警。

---

## S04 连接池打满

**现象**：接口报错，日志 `Connection is not available, request timed out after 2000ms`。CPU 往往不高。线程堵在 `HikariPool.getConnection`。

**先区分**：是池太小、连接泄漏（借了不还）、还是 SQL 太慢导致连接迟迟不归还。本实验是「借出后执行 2.5s 的 `SLEEP_MS`」，属于占用时间过长。

**步骤**：

1. 日志关键字。
2. Hikari `active` 是否顶满、`pending` 是否大于 0。
3. jstack 是否大量 `getConnection`。
4. 再查慢 SQL / 未关闭连接。

**命令**：

```bash
curl -s http://127.0.0.1:18082/actuator/metrics/hikaricp.connections.active
curl -s http://127.0.0.1:18082/actuator/metrics/hikaricp.connections.pending
jstack <PID> | grep HikariPool.getConnection | head
```

**预期**：`maximumPoolSize=2` 时 active=2、pending>0，等待超过 `connectionTimeout=2000` 后失败。

**本机证据**：`active=2.0`，`pending=6.0`；日志原文含 `lab-hikari - Connection is not available, request timed out after 2000ms (total=2, active=2, idle=0, waiting=4)`。压测 `ok=10`，失败 26。

**止血**：限流、杀掉明显的慢查询会话、临时增大池要看数据库能承受的连接数。  
**根治**：修慢 SQL、检查连接泄漏、池大小和超时、避免在事务里做远程调用。

**限制**：数据库是进程内 H2，不是 MySQL。没有复制延迟、没有真实的 `SHOW PROCESSLIST`。

---

## S05 下游超时

**现象**：本服务 504 或业务超时码，日志 `Read timed out`。下游 RT 高于本服务读超时。

**和 S03b 的关系**：下游慢但还没超过读超时，表现为 S03b 那种「慢成功 + 线程占满」。超过读超时，才变成 S05 的快速/准时失败。超时设太长，会先演变成线程池打满。

**步骤**：

1. 对比下游 RT 和本服务 connect/read timeout。
2. 看是 connect timeout 还是 read timeout。
3. 确认失败是本服务超时，还是下游自己返回 5xx。

**命令**：

```bash
curl -s 'http://127.0.0.1:18081/admin/delay?ms=2500'
curl -s -w '\ntime=%{time_total}\n' 'http://127.0.0.1:18080/api/order/detail?orderId=S05'
curl -s 'http://127.0.0.1:18081/admin/delay?ms=9000'
curl -s -w '\ntime=%{time_total}\n' --max-time 12 \
  'http://127.0.0.1:18080/api/order/detail?orderId=S05T'
```

**预期**：delay=2500、读超时 8s → HTTP 200，约 2.5s。delay=9000 → 约 8s 后 504，`error=inventory_timeout`，消息含 `Read timed out`。

**本机证据**：`long_timeout http=200 time=2.505`；`timeout http=504 time=8.015`；body `elapsedMs=8013`。

**止血**：把超时收到略高于下游正常 P99，失败后走降级。  
**根治**：下游 SLA、隔离、熔断、重试要有上限且只对幂等读谨慎使用。

---

## S06 慢 SQL

**现象**：接口慢，DB RT 高，连接被长时间占用，可能继续演化成 S04。

**步骤**：

1. 先确认是哪条 SQL：慢日志、APM、或本实验 access 日志里 `/api/db/slow` 的 `elapsedMs`。
2. `EXPLAIN` 看是否走索引、扫描行数、是否回表。本实验 H2 可用 `EXPLAIN`，但没有 MySQL 慢日志。
3. 对照：同一张表走 `order_no` 索引 vs `LIKE '%...%'` 扫描 vs 可控 `SLEEP_MS`。

**命令**：

```bash
curl -s 'http://127.0.0.1:18080/api/db/by-order-no?orderNo=ORD-42'
curl -s 'http://127.0.0.1:18080/api/db/scan?note=NEEDLE-ITEM'
curl -s 'http://127.0.0.1:18080/api/db/slow?ms=800'
```

**预期**：索引查询通常快于全表扫描；`/api/db/slow?ms=800` 的 `elapsedMs` 约 800。

**本机证据**：索引 `elapsedMs=9`，扫描 `elapsedMs=49`（8 万行 H2，差距存在但远小于生产大表），可控慢 SQL `elapsedMs=801`。

**止血**：限流该查询、临时加索引（评估锁表）、切只读库要确认延迟可接受。  
**根治**：索引与 SQL 改写、避免 `SELECT *` 和无前缀 `LIKE`、分页与覆盖索引。

**限制**：不能完整复现 MySQL 慢日志、执行计划突变、锁等待型慢 SQL。扫描接口只证明「无索引 LIKE 会更慢」，不能代替生产大表。可控 `SLEEP_MS` 用来稳定占用连接和拉长 RT，面试时要主动说明它是实验替身。

---

## S07 死锁

**现象**：部分请求永远不返回，相关线程 CPU 不高。重启后暂时恢复。

**和 S08 的区别**：死锁是循环等待，jstack 会打印 `Found one Java-level deadlock`。锁竞争是大家都在等同一把锁，但持有者还能往前走，没有环。

**步骤**：

1. jstack 看文件末尾有没有 deadlock 段。
2. 看互相等待的锁对象和代码行。
3. 保留 dump 后重启恢复。不要只重启不留栈。

**命令**：

```bash
curl -s --max-time 8 'http://127.0.0.1:18080/api/fault/deadlock?dir=ab' &
curl -s --max-time 8 'http://127.0.0.1:18080/api/fault/deadlock?dir=ba' &
sleep 2
jstack -l <PID> | grep -A 25 'Java-level deadlock'
```

**预期**：一条线程持有 A 等 B，另一条持有 B 等 A，栈在 `FaultController.deadlock`。

**本机证据**：`s07-deadlock-excerpt.txt` 记录了 `http-nio-18080-exec-1/4/7` 的循环等待。死锁后进程优雅停机会卡住，所以 `cleanup.sh` 会升级到 `kill -9`。

**止血**：重启或摘流该实例。  
**根治**：固定加锁顺序、缩小锁范围、超时锁（`tryLock`）、避免在锁内做远程调用。

---

## S08 锁竞争

**现象**：CPU 不高，延迟随并发上升，jstack 大量 `BLOCKED (on object monitor)`，但没有 deadlock 关键字。

**步骤**：

1. 状态分布里 BLOCKED 是否突出。
2. 看大家都在等哪一个锁对象。
3. 持有锁的那条线程在干什么：本实验是临界区 `sleep 200ms`。生产里常见是锁内查库、打日志、调下游。

**命令**：

```bash
# 并发打 /api/fault/lock
jstack -l <PID> | grep -B 2 -A 8 'BLOCKED'
```

**预期**：多条 `http-nio-*-exec-*` 停在 `FaultController.lock`，状态 BLOCKED。请求仍能完成，只是被串行化，平均耗时接近「并发数 × 持锁时间 / 线程数」的量级。

**本机证据**：`BLOCKED=9`；12 并发压测 49 次全 200，平均约 2124ms。

**止血**：限流该接口。  
**根治**：缩小临界区、分段锁、把 IO 移出锁、热点 key 拆分。

---

## S09 GC 导致接口抖动

**现象**：接口延迟出现尖刺，尖刺时间和 GC Pause 对齐。CPU 可能在 GC 期间升高。Young GC 频繁但停顿短时，用户不一定能感知；Full GC 或长时间 Mixed GC 更容易造成「周期性卡死」。

**步骤**：

1. 把接口耗时曲线和 GC 日志时间戳对齐。
2. `jstat -gcutil` 看 FGC/FGCT、YGC 是否异常。
3. 区分：分配速率过高、晋升失败、内存泄漏导致 Full GC、人为 `System.gc`。

**命令**：

```bash
# 验证脚本用 96m + SerialGC 放大停顿
grep Pause labs/prod-troubleshooting/.run/gc-a.log | tail
# 旁路探测
curl -s -o /dev/null -w '%{time_total}\n' http://127.0.0.1:18080/api/ok
```

**预期**：分配压力上来后，旁路 `/api/ok` 的 P99/max 明显高于基线；GC 日志出现较长 Pause。

**本机证据**（SerialGC，堆 96m）：基线 `/api/ok` P99 约 2.1ms；分配期间平均约 25.5ms，P99 约 319.5ms，max 约 354.3ms。GC 日志出现连续 `Pause Full (Allocation Failure)`，单次约 80～108ms。`jstat` 显示 `O=100.00`，`FGC=105`，`FGCT=8.798`。同一套分配在默认 G1 + 128m 上，Young Pause 可以只有 1ms 级，旁路 P99 几乎不动——所以「有 Young GC」不等于「接口一定抖」，要拿停顿时长和延迟曲线对齐。

**止血**：摘流、扩容、临时加大堆或调大 Young 区，先让停顿下来。  
**根治**：降分配速率、修泄漏、按延迟目标选收集器和堆大小，而不是只追吞吐。

**限制**：没有用生产常见的 G1 长停顿案例做完整复现；SerialGC 是为了在小堆实验里把停顿放大到可观察。CMS 已移除，面试不要把 CMS 当现行默认方案讲。

---

## S10 日志与监控定界

**现象**：有人报「系统慢」，但不知道慢在哪条路径、哪台机器。

**步骤**：

1. 监控看接口维度 P99，不要只看进程 CPU。
2. 日志按 path 聚合耗时：本实验 `/api/scope/fast` 约 2ms，`/api/scope/slow` 约 600ms。
3. 用 `X-Instance-Id` 看是不是单实例。
4. 用 `traceId` 串起一次请求。

**命令**：

```bash
curl -si http://127.0.0.1:18080/api/scope/fast | head
curl -si http://127.0.0.1:18080/api/scope/slow | head
grep 'path=/api/scope/' labs/prod-troubleshooting/.run/order-app.log | tail
```

**本机证据**：`s10-access-log.txt` 同时有 fast `elapsedMs=2` 和 slow `elapsedMs=602`，并带 `trace=`、`inst=a`。

**限制**：没有 Prometheus、Grafana、SkyWalking。定界方法可迁移，面板要按公司现有系统讲。

---

## S11 单实例与集群差异

见 [playbook 第 5 节](./playbook.md)。

**本机证据**：

- 共享下游 delay=1200ms：A 详情 `1.307s`，B 详情 `1.276s`。
- 只对 A 打锁竞争：轮询 `/api/ok`，A 平均 `637.8ms`，B 平均 `3.6ms`。

**限制**：两个本地端口不等于真实集群。没有健康检查摘除、没有连接排空、没有跨机房。

---

## S12 止血与根治

见 [playbook 第 6 节](./playbook.md)。

**本机证据**：止血前详情 `elapsedMs=2504` 且 HTTP 200；`fastFail=true` 后约 406ms 返回 504；下游恢复后 `elapsedMs=15`。

面试收尾建议：「止血保护的是线程和可用性，根治消灭的是慢调用本身。只止血不根治，高峰会再来。」
