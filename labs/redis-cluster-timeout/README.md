# Redis Cluster、客户端超时与阻塞命令

本目录补两组面试常问、现有模块没有单独落地的实验：

1. 本机 Redis Cluster：槽位、`MOVED`、主从复制、从节点 `READONLY`、杀掉主节点后的故障转移。
2. Java 客户端超时，以及 `BLPOP` 这类阻塞命令拖住业务线程。用日志和 `jstack` 对照。

不改根 `README.md`，不改未合并 PR #5 到 #9 里的文件。Java 侧用教学用最小 RESP 客户端，不引入 Jedis / Lettuce，避免本机没有 Maven 时跑不起来。

## 依赖

- Redis 7（本机验证用 `redis-server` / `redis-cli` 7.0.15）
- 完整 JDK 21（`javac`、`jstack`）
- curl、python3
- 不需要 Maven、Docker、Sentinel

端口：

| 用途 | 端口 |
|------|------|
| Cluster 节点 | `7101`–`7106` |
| 单机 Redis（超时与阻塞实验） | `7110` |
| Java 业务演示 | `18110` |

## 最短路径

```bash
cd labs/redis-cluster-timeout
chmod +x scripts/*.sh
./scripts/verify-all.sh
./scripts/cleanup.sh
```

手工看 Cluster：

```bash
./scripts/start-cluster.sh
./scripts/demo-cluster.sh
# 另开：对某个主节点 shutdown，再看 cluster nodes
./scripts/cleanup.sh
```

手工看超时：

```bash
./scripts/start-standalone.sh
./scripts/demo-timeout.sh
./scripts/cleanup.sh
```

手工看阻塞拖线程：

```bash
./scripts/start-standalone.sh
SO_TIMEOUT_MS=0 ./scripts/start-app.sh
curl -sS 'http://127.0.0.1:18110/api/block?key=lab:jobs&timeout=0' &
curl -sS 'http://127.0.0.1:18110/api/block?key=lab:jobs&timeout=0' &
curl -sS http://127.0.0.1:18110/api/status
curl -sS -w '\nHTTP %{http_code}\n' http://127.0.0.1:18110/api/ping
# 对 BizApp PID 打 jstack
redis-cli -p 7110 lpush lab:jobs job-1
redis-cli -p 7110 lpush lab:jobs job-2
./scripts/cleanup.sh
```

读超时保护：

```bash
SO_TIMEOUT_MS=800 ./scripts/start-app.sh
curl -sS -w '\nHTTP %{http_code}\n' 'http://127.0.0.1:18110/api/block?key=lab:jobs&timeout=0'
curl -sS http://127.0.0.1:18110/api/ping
```

## 接口

| 路径 | 作用 |
|------|------|
| `GET /health` | 存活。HTTP 线程多于业务名额，阻塞占满时仍可访问 |
| `GET /api/status` | `workers` / `inFlight` / `availableSlots` / 超时配置 |
| `GET /api/ping` | 业务名额空闲时对 Redis `PING`；名额占满返回 503 |
| `GET /api/block?key=&timeout=` | `BLPOP`。`timeout=0` 表示一直等 |
| `GET /api/push?key=&value=` | `LPUSH`，用来解开阻塞 |

业务名额默认 2。`soTimeoutMs=0` 表示 Java socket 读超时无限等待。

## 预期现象

Cluster：

1. `cluster_state:ok`，3 主 3 从，16384 槽全部分配。
2. `CLUSTER KEYSLOT` 能算出 key 的槽；`{user}:1` 与 `{user}:2` 同槽。
3. `redis-cli -c` 能读写；对非 owner 主节点直接 `GET` 会看到 `MOVED <slot> <ip:port>`。
4. 主节点 `role:master` 且 `connected_slaves:1`；从节点 `role:slave`、`master_link_status:up`。
5. 从节点未开 `READONLY` 时 `GET` 返回 `MOVED`；同一连接先 `READONLY` 再 `GET` 能读到复制过来的值。
6. 对持有目标 key 的主节点 `SHUTDOWN` 后，原从节点提升为 `master`，集群回到 `ok`，原 key 仍可读。

超时与阻塞：

1. 带连接超时和读超时的 `PING` 成功。
2. 连文档网段 `192.0.2.1:6379` 时，连接超时触发 `SocketTimeoutException: Connect timed out`。
3. 对空列表 `BLPOP` 且 `soTimeout` 小于阻塞等待时，出现 `Read timed out`。
4. `soTimeoutMs=0` 时两条 `BLPOP` 会让 Redis `blocked_clients` 变为 2，`/api/status` 显示 `inFlight=2`，`/api/ping` 返回 503。
5. 此时 `jstack` 里 `redis-biz-*` 停在 `BizApp.block` → `RespClient.readReply` → `NioSocketImpl.read` / `Net.poll`。状态名是 `RUNNABLE`，要看栈帧，不要只看状态。
6. `LPUSH` 后阻塞请求返回，`/api/ping` 恢复。
7. 把 `soTimeoutMs` 设为 800 后，同样的 `BLPOP` 约在读超时附近返回 504，随后 `/api/ping` 仍可用。

## 面试题

见 [docs/interview.md](docs/interview.md)。

## 已验证

见 `evidence/verified/`。数字只对当次运行有效。

## 限制

见 [docs/limitations.md](docs/limitations.md)。
