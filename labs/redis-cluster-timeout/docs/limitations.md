# 复现限制

- 本实验做的是 Redis Cluster，没有搭 Sentinel。Sentinel 的主观下线、客观下线和选主过程只能口述，不能拿本目录的 `cluster nodes` 当 Sentinel 证据。
- Cluster 六个节点都在同一台机器、同一回环地址。能看到槽位、主从和本机故障转移，不能代表跨机房网络分区、脑裂或真实磁盘故障。
- 故障转移是对本机主节点执行 `SHUTDOWN nosave`，不是拔网线或杀宿主机。
- Java 客户端是教学用最小 RESP 实现，只覆盖 `PING` / `GET` 语义所需的读写和 `BLPOP` / `LPUSH`。没有演示 Jedis、Lettuce、Spring Data Redis 的超时参数名，面试时要自己映射到所用客户端。
- 没有连接池。生产里还要单独看池等待超时，它和 socket 读超时不是同一件事。
- 连接超时探测打的是文档网段 `192.0.2.1`，用来稳定制造 `Connect timed out`。这不是某次真实下游故障。
- `DEBUG SLEEP` 未使用。阻塞现象用 `BLPOP` 制造。
- 未演示 Cluster 下的跨槽事务、`ASK` 重定向、槽迁移中的中间态。
- 未演示 Redis 与 Java 之间的 TLS、ACL、哨兵自动发现。
- 根 `README.md` 按任务要求未改，仓库首页暂时看不到本目录。
- 当次毫秒数、槽号、节点 ID 会随运行变化，不能写成生产指标。
