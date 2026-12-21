# 连接泄漏：借出不归还，连接池耗尽

线上排查模块 S04 演示的是：连接**借出后执行慢 SQL**，请求还在跑，池被占满。本实验演示另一条更隐蔽的路径：请求已经返回，连接却没有 `close`，池里的连接一张张消失，后面的正常请求开始排队超时。

本实验用教学连接池，不改 `labs/prod-troubleshooting/` 里的 Hikari 配置。面试时要把机制讲清楚，再映射到 HikariCP。

## 依赖

- 完整 JDK 21（`HttpServer`、`jstack`）
- curl、python3
- 默认端口 `19180`
- 不需要 Maven、真实数据库、Docker

## 最短路径

```bash
cd labs/connection-leak
chmod +x scripts/*.sh
./scripts/verify-all.sh
./scripts/cleanup.sh
```

手工复现：

```bash
./scripts/start.sh
./scripts/reproduce.sh
./scripts/cleanup.sh
```

## 接口

| 路径 | 作用 |
|------|------|
| `GET /health` | 存活 |
| `GET /api/ok` | 借连接、查询、`finally` 归还 |
| `GET /api/leak` | 借连接后故意不归还，请求仍返回 200 |
| `GET /api/pool` | `active` / `idle` / `waiting` / 借出线程与栈 |
| `GET /api/reset` | 把泄漏连接强制归还，用来对照恢复 |

池大小固定为 3，借连接超时 1500ms。

## 复现命令

```bash
curl -sS http://127.0.0.1:19180/api/pool
curl -sS http://127.0.0.1:19180/api/ok
curl -sS http://127.0.0.1:19180/api/leak
curl -sS http://127.0.0.1:19180/api/leak
curl -sS http://127.0.0.1:19180/api/leak
curl -sS http://127.0.0.1:19180/api/pool
curl -sS -w '\nHTTP %{http_code}\n' http://127.0.0.1:19180/api/ok
# 另开：对 PID 打 jstack
curl -sS http://127.0.0.1:19180/api/reset
curl -sS http://127.0.0.1:19180/api/ok
```

## 预期现象

1. 正常 `/api/ok` 之后：`active=0`，`idle=3`。
2. 三次 `/api/leak` 都返回 200，但池变成 `active=3`，`idle=0`，`leakedHeld=3`。请求线程已经结束，holders 里仍能看到借出栈。
3. 再打 `/api/ok`：等待约 1500ms 后 HTTP 503，正文含 `Connection is not available`。
4. 等待期间 jstack 能看到业务线程停在 `SimpleConnectionPool.borrow`。
5. `/api/reset` 之后 `/api/ok` 恢复 200。

和 S04 的差别：S04 的持有者是还在执行的慢请求；本实验的持有者是**已经结束的请求留下的连接**。所以只看“当前有没有慢 SQL”会漏判。

## 映射到 HikariCP（口述用）

- 业务代码必须 `try-with-resources` 关闭 `Connection` / `Statement` / `ResultSet`。
- `leakDetectionThreshold` 可在连接借出过久时打出借出栈，用来抓“谁借了没还”。
- 池耗尽时常见日志：`Connection is not available, request timed out`。
- 指标：`active` 顶满、`idle=0`、`pending/waiting` 上升。
- 重启能暂时恢复，因为进程没了，泄漏连接也没了；根治要补关闭路径，并查异常分支是否漏关。

本实验的池是教学实现，日志字段是仿 Hikari 的句子，不是真的 HikariCP。

## 面试题

见 [docs/interview.md](docs/interview.md)。

## 已验证

见 `evidence/verified/`。

## 限制

- 没有真实 JDBC / MySQL / HikariCP，不能代替生产连接池参数结论。
- 教学池在 `borrow` 上 `wait`，jstack 状态是 `WAITING`/`TIMED_WAITING`；Hikari 内部实现不同，要看实际栈帧。
- 未演示连接泄漏叠加慢 SQL、未演示数据库端 `max_connections` 被打满。
- `/api/reset` 是实验开关，生产不能靠“手工把连接塞回池”当方案。
