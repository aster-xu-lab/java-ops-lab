# 复现限制

- Sentinel、连接池、槽迁移、本机分区都跑在同一台机器上。能证明机制和客户端现象，不能代表跨机房 RTT、磁盘故障或真实交换机分区。
- Sentinel 故障转移是对本机主节点执行 `SHUTDOWN nosave`，不是拔网线或杀宿主机。
- 本机分区用两个回环地址和 `iptables DROP` 模拟。当次验证看到跨地址丢包、多数派本地 key 仍可读、从多数派访问少数派 key 超时。观察窗口内两侧 `cluster_state` 仍为 `ok`，没有看到节点被标成 `fail`，也没有看到少数派拒写或分区后的自动 failover。不能把这次实验说成已经复现了生产网络分区后的集群裁决。
- 分区实验需要免密 `sudo` 和 `iptables`。没有这些权限时，`verify-all.sh` 会跳过 N1，其它项仍可跑。
- Java 客户端用的是 Jedis 5.1.5，不是 Lettuce，也不是 Spring Data Redis。面试时要把参数名映射到实际使用的客户端。
- 连接超时探测打的是文档网段 `192.0.2.1`，用来稳定制造连接失败。这不是某次真实下游故障。
- `CLIENT PAUSE` 只用来在本机制造读超时，不是生产故障注入手段。
- 槽迁移是手工 `SETSLOT` + `MIGRATE` 一个 key，不是 `redis-cli --cluster rebalance` 的完整搬迁，也没有在迁移过程中加压测。
- 未演示 TLS、ACL、Sentinel 密码、Cluster 总线加密、跨槽事务。
- 根 `README.md` 未改，仓库首页暂时看不到本目录。
- 当次毫秒数、槽号、节点 ID、iptables 计数会随运行变化，不能写成生产指标。
- 已有 `labs/redis-cluster-timeout/scripts/verify-all.sh` 在本机复跑仍为 `PASS=7 FAIL=0`。复跑会改写该目录 `evidence/verified/` 里的当次数字，提交时已恢复，避免把无关证据带进本 PR。
