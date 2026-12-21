# Redis Sentinel、连接池超时、槽迁移与本机分区：面试题与参考答案

每题先给主答，再给追问。答案按可口述长度写。实验现象以本目录 `evidence/verified/` 当次记录为准，复跑时端口角色、毫秒数和节点 ID 可能变化。

---

## Sentinel 与主从

### Q1. Sentinel 解决什么问题？它和 Cluster 有什么差别？

**答**：Sentinel 监控一套主从，主节点客观下线后自动选一个从节点提升为新主，并通知其它从节点改挂新主。数据仍是一份全集，客户端通过 Sentinel 询问当前主节点地址。Cluster 把 16384 个槽分到多个主节点，同时做分片和局部 failover。本实验起了一主一从和三个 Sentinel，`quorum=2`。已有目录 `labs/redis-cluster-timeout/` 做的是 Cluster，不要把两套现象混在一起讲。

**追问：为什么 Sentinel 通常至少三个？**  
客观下线和选主需要多数派同意。三个 Sentinel、`quorum=2` 时，挂掉一个 Sentinel 仍能完成 failover。本实验就是三个 Sentinel。

**追问：客户端为什么不要把主节点地址写死？**  
failover 后主节点端口会变。本实验里 Sentinel 先指向 `7201`，切主后指向 `7202`。`JedisSentinelPool` 在切主后连到 `127.0.0.1:7202`，并读到原值 `before-failover`。

### Q2. 主观下线和客观下线有什么差别？

**答**：某个 Sentinel 在 `down-after-milliseconds` 内 ping 不通主节点，就把它标成主观下线 `s_down`。只有达到 quorum 的 Sentinel 都认为主节点主观下线，才变成客观下线 `o_down`，随后才进入选主和 failover。本实验把 `down-after-milliseconds` 设成 2000。对 `7201` 执行 `SHUTDOWN nosave` 后，时间线先看到 `master,disconnected`，再看到 `s_down`，随后看到 `s_down,o_down,...,failover_in_progress`。Sentinel 日志里有 `+sdown`、`+odown master mymaster ... #quorum 2/2`、`+switch-master mymaster 127.0.0.1 7201 127.0.0.1 7202`。

**追问：为什么刚看到从节点变成 master，客户端仍可能失败？**  
角色切换和 Sentinel 对外公布新主不是同一瞬间。本实验等到 Sentinel 公布的主端口变成 `7202`、flags 回到 `master`、并且 `GET` 读到原值，才判定恢复。

**追问：旧主回来会怎样？**  
Sentinel 会把旧主改成新主的从节点。本实验重新拉起 `7201` 后，它的 `role` 变成 `slave`，`master_port:7202`，`master_link_status:up`。刚改角色时链路可能短暂为 `down`，要等到 `up` 再判断复制恢复。

### Q3. 从节点在 Sentinel 架构里能不能读？

**答**：可以读，但默认读到的是异步复制过来的数据，可能落后于主节点。本实验在切主前，从节点 `7202` `role:slave`、`master_link_status:up`，能读到主节点写入的 `before-failover`。这和 Cluster 从节点默认拒绝读、需要 `READONLY` 不是同一套规则。

**追问：读写分离要注意什么？**  
刚写入立刻读从，可能 miss 或读到旧值。对一致性敏感的读应走当前主节点。failover 期间还要处理主节点地址变化。

---

## Jedis 连接池超时

### Q4. 连接池等待超时、连接超时、读超时分别卡在哪一步？

**答**：池等待超时卡在“向池借连接”：池里没有空闲连接，等到 `maxWait` 仍借不到就失败。连接超时卡在 TCP 握手。读超时卡在命令发出后等响应。这三件事不是同一个参数。本实验里，`maxTotal=2` 且两条连接未归还时，第三条借连接失败，当次 `elapsedMs=592`，异常为 `Could not get a resource from the pool`，原因是 `Timeout waiting for idle object, borrowMaxWaitDuration=PT0.4S`。连 `192.0.2.1:6379` 时出现 `JedisConnectionException`。`CLIENT PAUSE` 期间 `GET` 出现 `SocketTimeoutException: Read timed out`。

**追问：池子加大就能解决超时吗？**  
不能。下游慢或阻塞命令会把已借出的连接占住。池子更大只是让更多线程一起堵住。要先分清是借不到连接，还是借到了但 Redis 迟迟不回。

**追问：连接归还后为什么还要再打一次 PING？**  
用来证明失败的是“当时借不到”，不是 Redis 本身挂了。本实验归还两条连接后，`PING` 恢复为 `PONG`。

### Q5. 为什么给 Jedis 设了 `socketTimeout`，`BLPOP 0` 仍可能一直等？

**答**：Jedis 把普通命令和阻塞命令的 socket 超时分开。`socketTimeoutMillis` 主要约束普通命令；`BLPOP` 这类阻塞命令走 `blockingSocketTimeoutMillis`。本实验里，`blockingSocketTimeoutMillis=400` 时，`BLPOP 0` 当次约 `627ms` 失败，原因为 `Read timed out`。只设 `socketTimeoutMillis=400`、阻塞超时保持默认时，客户端进程在 2 秒内没有返回，验证脚本用 `timeout` 结束它，退出码 `124`。

**追问：生产上怎么设？**  
阻塞消费要单独设阻塞超时，并且通常放到独立线程，不要和普通接口共用同一批请求线程。普通 `GET`/`SET` 用较短的 socket 读超时。池等待超时要小于入口超时。

**追问：这和已有 Redis 实验里的教学 RESP 客户端有什么差别？**  
已有实验用最小 RESP 客户端演示 `Socket.connect` 超时和 `setSoTimeout`。本实验换成 Jedis 连接池，能看到池等待超时，以及阻塞命令超时参数和普通读超时不是同一个开关。

### Q6. 线上接口卡住、CPU 不高，你怎么区分是池耗尽还是 Redis 读超时？

**答**：先看线程栈。大量线程停在连接池 `borrow` / `getResource`，同时池的 active 接近 maxTotal，优先怀疑池耗尽或连接泄漏。大量线程停在 socket 读，同时 Redis `blocked_clients` 或慢日志升高，优先怀疑命令阻塞或下游慢。再核对三类超时有没有分别配置。本实验没有把业务 HTTP 线程池再做一遍，那一组现象见已有 `labs/redis-cluster-timeout/`。

**追问：只加大超时或只加大池子行不行？**  
只能短时缓冲。阻塞命令还在、泄漏还在，更大的池会挂住更多线程。要先让等待有上限，再查泄漏和慢命令。

---

## 槽迁移与本机分区

### Q7. `ASK` 和 `MOVED` 有什么差别？你怎么在本机看到？

**答**：`MOVED` 表示槽已经永久归新节点，客户端应更新本地槽表。`ASK` 出现在槽迁移过程中，只对这一次请求生效，客户端应先发 `ASKING`，再向目标节点重试，不应立刻改槽表。本实验把 `mig:1` 所在槽 `212` 从 `7301` 迁到 `7302`。key 还在源节点时，源节点 `GET` 得到 `migrated-value`，目标节点直接 `GET` 返回 `MOVED 212 127.0.0.1:7301`。`MIGRATE` 之后，源节点返回 `ASK 212 127.0.0.1:7302`；目标节点 `ASKING` 后再 `GET` 读到值。全部节点 `SETSLOT ... NODE` 之后，旧 owner 返回 `MOVED 212 127.0.0.1:7302`，`-c` 仍读到 `migrated-value`。

**追问：迁移过程中为什么目标节点直接 GET 会 MOVED 回源节点？**  
槽还没宣布归目标节点。目标节点处于 `IMPORTING`，没有 `ASKING` 的普通请求仍按旧槽表处理。

**追问：hash tag 和槽迁移有什么关系？**  
同一 hash tag 的 key 在同一槽，会一起迁。本实验只迁了一个槽上的一个 key，用来把 `ASK`/`MOVED` 暴露出来。

### Q8. 本机怎么模拟跨机分区？你实际看到了什么？

**答**：把 Cluster 节点分到 `127.0.0.1` 和 `127.0.0.2`，再用 `iptables` 丢掉这两个地址之间的流量。这能模拟“客户端和多数派在一侧、少数派在另一侧”的可达性，但仍然是同一台机器。本实验分区前 3 主 3 从。分区后，多数派本地 key `part:maj` 仍读到 `maj-ok`；从多数派访问少数派槽上的 `iso:3` 超时，`redis-cli` 退出码 `124`；`iptables` 计数增加。

**追问：为什么不能说已经复现了跨机房脑裂 failover？**  
当次观察窗口里，两侧 `cluster_state` 仍是 `ok`，少数派主节点在多数派看到的 flags 仍是 `master`，没有看到 `fail`、少数派拒写或分区后的自动提升。回环地址加 `DROP` 会让 TCP 重传拖一段时间，不能等同于真实机房链路中断后的集群裁决。面试里应把“客户端已经访问不到少数派”和“集群是否完成 fail 判定”分开讲。

**追问：少数派为什么不能继续当完整集群用？**  
Cluster 需要多数主节点才能授权 failover。少数派即使进程还在，也不应被当成可写的完整集群。本实验没有在观察窗口内看到少数派 `cluster_state` 变成 `fail`，所以这一点只作为机制口述，不拿当次 `cluster_state:ok` 当反证去否定官方规则，只说明本机这次没有跑到那一步。

### Q9. 你怎么把这次实验讲成简历上的一段，而不编造生产事故？

**答**：写成“在 java-ops-lab 新增 Redis Sentinel 与连接池实验：本机一主一从加三个 Sentinel，复现主从复制、sdown/odown、切主、旧主重新加入，以及 JedisSentinelPool 在切主后读到新主；用 JedisPool 对照池等待超时、连接超时、CLIENT PAUSE 读超时，并验证 BLPOP 需要单独的阻塞读超时；在本机 Cluster 上手工迁移一个槽，看到 ASK 和 MOVED；用两个回环地址和 iptables 观察分区后多数派本地 key 仍可读、少数派 key 访问超时”。可以写自己实际跑过的命令和现象。

不要写：未发生的生产 Redis 故障时长，未测量的性能提升，把本机回环分区说成已经做过跨机房容灾，把当次没有出现的 `cluster_state:fail` 说成已经验证，把 Jedis 说成已经在 Lettuce / Spring Data Redis 上验证过。
