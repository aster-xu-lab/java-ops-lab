# Redis Sentinel、Jedis 连接池超时、槽迁移与本机分区

本目录补 `labs/redis-cluster-timeout/` 当时写明未做的几项，且尽量在本机跑通：

1. Redis Sentinel：一主一从、三个 Sentinel、主观下线 / 客观下线、故障转移、旧主重新加入。
2. Java 客户端连接池：Jedis `JedisPool` / `JedisSentinelPool` 的池等待超时、连接超时、读超时，以及 `BLPOP` 的阻塞读超时。
3. Cluster 槽迁移：`MIGRATING` / `IMPORTING`、`ASK`、完成后的 `MOVED`。
4. 跨机分区里本机能做的部分：两个回环地址加 `iptables` 丢掉跨地址流量，观察客户端可达性。

不改 `labs/redis-cluster-timeout/` 的脚本和既有 verify。不改根 `README.md`。

## 依赖

- Redis 7（本机验证用 `redis-server` / `redis-cli` 7.0.15；Ubuntu 包用 `redis-server <conf> --sentinel` 启动 Sentinel）
- 完整 JDK 21
- Maven 3.8+（拉取 Jedis 5.1.5）
- python3
- 分区实验还需要免密 `sudo`、`iptables`，以及回环地址 `127.0.0.2`

端口：

| 用途 | 地址 |
|------|------|
| Sentinel 主 / 从 | `127.0.0.1:7201` / `7202` |
| Sentinel 进程 | `27201`–`27203` |
| 连接池实验单机 Redis | `7210` |
| 槽迁移 Cluster | `7301`–`7306` |
| 分区 Cluster 多数派 | `127.0.0.1:7401/7402/7404/7405` |
| 分区 Cluster 少数派 | `127.0.0.2:7403/7406` |

已有 Cluster 实验占用 `7101`–`7106` 和 `7110`，本目录不复用这些端口。

## 最短路径

```bash
cd labs/redis-sentinel-pool
chmod +x scripts/*.sh
./scripts/verify-all.sh
./scripts/cleanup.sh
```

手工看 Sentinel：

```bash
./scripts/start-sentinel.sh
redis-cli -p 7201 set sentinel:probe before-failover
redis-cli -p 7202 get sentinel:probe
redis-cli -p 27201 sentinel master mymaster
redis-cli -p 7201 shutdown nosave
# 等待数秒后
redis-cli -p 27201 sentinel get-master-addr-by-name mymaster
redis-cli -p 7202 get sentinel:probe
./scripts/cleanup.sh
```

手工看连接池超时：

```bash
./scripts/start-standalone.sh
mvn -q -DskipTests package
mvn -q -DincludeScope=runtime dependency:build-classpath -Dmdep.outputFile=out/classpath.txt
CP="target/classes:$(cat out/classpath.txt)"
java -cp "$CP" lab.redis.PoolTimeoutDemo ping 127.0.0.1 7210
java -cp "$CP" lab.redis.PoolTimeoutDemo pool-wait 127.0.0.1 7210 2 400
java -cp "$CP" lab.redis.PoolTimeoutDemo connect-timeout 192.0.2.1 6379 400
java -cp "$CP" lab.redis.PoolTimeoutDemo read-timeout 127.0.0.1 7210 400 2500
java -cp "$CP" lab.redis.PoolTimeoutDemo blpop-block-timeout 127.0.0.1 7210 400
./scripts/cleanup.sh
```

## 预期现象

Sentinel：

1. 主节点 `role:master`、`connected_slaves:1`；从节点 `role:slave`、`master_link_status:up`，能读到主节点写入的值。
2. 三个 Sentinel 互相发现，`quorum=2`，`SENTINEL get-master-addr-by-name mymaster` 指向 `7201`。
3. 对主节点 `SHUTDOWN nosave` 后，Sentinel 日志出现 `+sdown`、`+odown`、`+switch-master`。原从提升为 master，原 key 仍可读。
4. 旧主重新拉起后，会被改成新主的从节点，`master_link_status:up`。
5. `JedisSentinelPool` 在故障转移后连到新主，并能读到原值。

连接池：

1. `JedisPool` `PING` 返回 `PONG`。
2. `maxTotal=2` 时借出两条连接后，第三条在 `maxWait` 附近失败，异常信息含 `Could not get a resource from the pool`。归还后 `PING` 恢复。
3. 连接 `192.0.2.1:6379` 时出现连接失败 / 超时。
4. `CLIENT PAUSE` 期间 `GET` 触发 `SocketTimeoutException: Read timed out`。
5. `BLPOP 0` 在设置了 `blockingSocketTimeoutMillis` 后读超时；只设 `socketTimeoutMillis` 时，短时间内不会返回。

槽迁移：

1. 迁移中、key 还在源节点时，源节点 `GET` 成功；目标节点直接 `GET` 返回 `MOVED` 指向源节点。
2. `MIGRATE` 之后，源节点对已迁走的 key 返回 `ASK <slot> <dest>`。
3. 目标节点先 `ASKING` 再 `GET` 能读到值。
4. 各节点 `CLUSTER SETSLOT <slot> NODE <dest>` 之后，旧 owner 返回 `MOVED`，`-c` 仍能读到值。

本机分区：

1. 分区前 3 主 3 从，`cluster_state:ok`。
2. `iptables` 丢掉 `127.0.0.1` 与 `127.0.0.2` 之间的流量后，多数派本地 key 仍可读。
3. 从多数派访问少数派槽上的 key 会超时。
4. 当次观察窗口里，两侧 `cluster_state` 仍可能是 `ok`，节点 flags 也未必变成 `fail`。这一点写进限制，不把它说成已经完成跨机房 failover。

## 面试题

见 [docs/interview.md](docs/interview.md)。

## 已验证

见 `evidence/verified/`。数字只对当次运行有效。

## 限制

见 [docs/limitations.md](docs/limitations.md)。
