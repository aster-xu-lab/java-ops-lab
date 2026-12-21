# 学习留痕：Redis Cluster 与客户端超时

- 日期：2026-12-21（Asia/Shanghai）
- 仓库：`aster-xu-lab/java-ops-lab`
- 基线：`main`（`57aed22`）
- 分支：`cursor/redis-cluster-timeout-d7c2`
- PR：https://github.com/aster-xu-lab/java-ops-lab/pull/10
- 合并：2026-12-21 11:08（Asia/Shanghai），合并提交 `f219c6f31a4d8adc62f3c8f4eef5c1d1a497a75a`。合并前 CI 10 项通过，无合并冲突。
- 范围：只新增 `labs/redis-cluster-timeout/`。当时未改根 `README.md`。

## 已验证事实

补了此前学习留痕里写明未验证的两项：

1. Redis Cluster：本机 3 主 3 从，演示槽位、`MOVED`、主从、`READONLY`、主节点退出后的故障转移。
2. Java 客户端超时，以及 `BLPOP` 阻塞命令拖住业务线程。用日志、`blocked_clients` 和 `jstack` 说明。

每个实验有中文说明、复现命令、预期现象、面试题与参考答案。验证脚本实际跑通后，证据写进 `labs/redis-cluster-timeout/evidence/verified/`。

本机原先没有 Redis，安装了 Ubuntu 包 `redis-server` / `redis-tools` 7.0.15。系统服务没有随包装启动，实验脚本自己拉起进程。

### 验证环境

- OpenJDK 21.0.13
- 完整 JDK：`javac`、`jstack`
- Redis server / cli 7.0.15
- curl、python3
- 本机无 Maven，Java 侧用教学 RESP 客户端，不依赖 Jedis / Lettuce
- Cluster 与单机 Redis 都由脚本在本机拉起，未使用 Docker

数字只对 2026-12-21 这次运行有效，复跑会变。不把这些计数写成生产收益。

验证时间：脚本记录 `2026-12-21T02:50:09Z`，即 2026-12-21 10:50（Asia/Shanghai）。  
汇总：`labs/redis-cluster-timeout/evidence/verified/verify-summary.txt` → `PASS=7 FAIL=0`。

| 场景 | 当次看到的证据 |
|------|----------------|
| C1 拓扑 | `cluster_state:ok`，`cluster_slots_assigned:16384`，3 主 3 从 |
| C2 槽位 | `user:1001` 槽 `5712`；`{user}:1` 与 `{user}:2` 槽都是 `5474`；非 owner 主节点返回 `MOVED 5712 127.0.0.1:7102`；`-c` 读到 `alice` |
| C3 主从 | 主 `7102` `role:master`、`connected_slaves:1`；从 `7106` `role:slave`、`master_link_status:up`；未 `READONLY` 时 `GET` 为 `MOVED`；同一连接 `READONLY` 后读到 `alice` |
| C4 故障转移 | 对 `7102` `SHUTDOWN nosave` 后，原从 `7106` 变为 master 并接管 `5461-10922`；`cluster_state=ok`；原 key 仍读到 `alice` |
| T1 超时 | `PING` 成功，当次 `elapsedMs=26`；连 `192.0.2.1:6379`、连接超时 400ms，当次 `elapsedMs=429`，`Connect timed out`；`BLPOP` 读超时 500ms，当次 `elapsedMs=534`，`Read timed out` |
| B1 阻塞拖线程 | 两条 `BLPOP` 后 `blocked_clients:2`，`inFlight=2`，`availableSlots=0`，`/api/ping` HTTP 503；jstack 中 `redis-biz-5` / `redis-biz-6` 为 `RUNNABLE`，栈在 `BizApp.block` → `RespClient.readReply` → `NioSocketImpl.read` → `Net.poll`；`LPUSH` 后两条阻塞分别回到 `lab:jobs|job-1` / `lab:jobs|job-2`，随后 `PING` 恢复 |
| B2 读超时保护 | `soTimeoutMs=800` 时 `/api/block` HTTP 504，当次 `elapsedMs=814`，`Read timed out`；随后 `/api/ping` 返回 `PONG` |

第一次实现时踩过的坑，已改掉再复测：

- Cluster 刚创建时从节点角色和复制链路尚未稳定，立刻读 `cluster nodes` 会把从节点看成 master。启动脚本改为等到 3 主 3 从且 `master_link_status:up`。
- `READONLY` 是连接级命令。两次独立的 `redis-cli` 调用里，后一次 `GET` 仍返回 `MOVED`。改成同一连接先 `READONLY` 再 `GET`。
- 从节点刚提升为 master 时，集群可能仍是 `fail`，此时 `GET` 会遇到 `CLUSTERDOWN`。验证改为等到 `cluster_state=ok`。
- 业务名额被 `BLPOP` 占满时，若 `/api/status` 也走同一批被占满的处理路径，验证脚本会挂住。改为 HTTP 线程多于业务名额，状态接口仍可返回。

仓库现有 GitHub Actions 跑的是 Java CI/CD 工作流，不是本 Redis 实验。PR 提交 `f36e50d` 上 10 项检查通过，只说明未破坏现有流水线。本实验的通过结论来自本机 `verify-all.sh`。

## 未验证 / 限制

- 未搭 Sentinel。
- 未使用 Jedis、Lettuce、Spring Data Redis、连接池。
- 未做槽迁移、`ASK`、跨槽事务、TLS、ACL。
- 未做跨机器网络分区。

## 简历表述（仅使用已验证事实）

只覆盖已完成、已本地验证的工作：

> 在 java-ops-lab 新增 Redis 面试实验：本机拉起 3 主 3 从 Cluster，复现槽位计算、MOVED 重定向、主从复制、从节点 READONLY 和主节点退出后的故障转移；用 Java socket 连接超时与读超时对照 PING、不可达地址和 BLPOP；用 blocked_clients 与 jstack 说明无限等待的阻塞命令会停在 socket 读并占满业务名额，设置读超时后请求失败且后续探测仍可用。实验配有中文说明、复现命令和面试问答，本地验证脚本 7 项检查通过。

可补充的技能关键词：Redis Cluster、哈希槽、MOVED、主从复制、故障转移、客户端超时、BLPOP、jstack。

不要写：

- 未发生的生产 Redis 故障处理、未测量的线上收益。
- 把本机 Cluster 说成已经做过 Sentinel 或跨机房容灾。
- 把教学 RESP 客户端说成已经在 Jedis / Lettuce 生产参数上验证。
- 把某一次的槽号、毫秒数或节点 ID 说成稳定指标。

## 相关路径

- 实验说明：`labs/redis-cluster-timeout/README.md`
- 面试题：`labs/redis-cluster-timeout/docs/interview.md`
- 限制：`labs/redis-cluster-timeout/docs/limitations.md`
- 一键验证：`labs/redis-cluster-timeout/scripts/verify-all.sh`
- 当次证据：`labs/redis-cluster-timeout/evidence/verified/`
