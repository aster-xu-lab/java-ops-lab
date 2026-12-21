# 补充验证：MySQL 慢日志与锁等待、Redis、MAT

日期：2026-12-21（Asia/Shanghai）  
范围：只补此前「未验证」项。不改原 12 场景脚本，不改根 README。

原模块默认仍是 H2 + 本地进程。下面是另起的真实中间件与 MAT 证据。

## 环境

- MySQL 8.0.46，本机 `127.0.0.1:3306`
- Redis 7.0.15，本机 `127.0.0.1:6379`
- Eclipse MAT 1.17.0，headless `ParseHeapDump.sh`
- 生成 dump 的 JDK：OpenJDK 21.0.13
- 本环境 PID 1 不是 systemd，MySQL / Redis 为手工拉起

## 1. MySQL 慢日志

做法：

1. 建库 `opslab_followup`，表 `orders` 10000 行，`order_no` 有索引，`payload` 无索引。
2. `slow_query_log=ON`，`long_query_time=0.2`，`log_queries_not_using_indexes=ON`。
3. 执行 `SELECT SLEEP(1)`、无索引 `LIKE`、走索引的 `order_no` 查询。

当次慢日志：

- `SELECT SLEEP(1)`：`Query_time: 1.000181`
- `SELECT COUNT(*) FROM orders WHERE payload LIKE '%not-exist%'`：`Query_time: 0.004677`，`Rows_examined: 10000`。因打开了 `log_queries_not_using_indexes` 被记下，本身不到 0.2 秒。
- 走索引的 `order_no='NO42'` 未进入慢日志。

证据：[`labs/prod-troubleshooting/evidence/followup/mysql-slow-query.txt`](../../labs/prod-troubleshooting/evidence/followup/mysql-slow-query.txt)

面试口径：慢日志既看耗时，也看是否扫了很多行。1 万行 `LIKE` 只有几毫秒，不能外推成生产大表。

## 2. MySQL 锁等待

做法：会话 A `UPDATE ... WHERE id=1` 后 `SLEEP(8)` 不提交；会话 B 更新同一行。

当次看到：

- `SHOW FULL PROCESSLIST`：B 的状态是 `updating`，SQL 为 `UPDATE orders SET payload='waiter' WHERE id=1`
- `performance_schema.data_lock_waits` 与 `sys.innodb_lock_waits` 都有记录
- `SHOW ENGINE INNODB STATUS`：`LOCK WAIT`，`TRX HAS BEEN WAITING 2 SEC FOR THIS LOCK TO BE GRANTED`，锁在 `PRIMARY` 上，`lock_mode X locks rec but not gap waiting`
- A 提交后 B 成功，`waiter_elapsed_ms=6994`

证据：

- [`mysql-processlist-waiting.txt`](../../labs/prod-troubleshooting/evidence/followup/mysql-processlist-waiting.txt)
- [`mysql-sys-innodb-lock-waits.txt`](../../labs/prod-troubleshooting/evidence/followup/mysql-sys-innodb-lock-waits.txt)
- [`mysql-innodb-trx-excerpt.txt`](../../labs/prod-troubleshooting/evidence/followup/mysql-innodb-trx-excerpt.txt)
- [`mysql-waiter-result.txt`](../../labs/prod-troubleshooting/evidence/followup/mysql-waiter-result.txt)

这和 Java 死锁不同：这里是 InnoDB 行锁等待，事务提交后等待方继续执行。

## 3. Redis

当次跑通：

- `PING` → `PONG`
- `SET` / `GET` / `EXPIRE` / `TTL`
- `SLOWLOG`：把 `slowlog-log-slower-than` 设为 0 后，能看到 `SET` / `GET`
- `BLPOP` 阻塞期间 `CLIENT LIST` 出现 `flags=b`、`cmd=blpop`，`INFO clients` 中 `blocked_clients:1`；随后 `LPUSH`，`BLPOP` 返回 `job-1`

未跑通：`DEBUG SLEEP`。默认配置返回 `ERR DEBUG command not allowed`。慢日志证据改用阈值 0，不假装执行过 DEBUG。

证据：[`redis-basic.txt`](../../labs/prod-troubleshooting/evidence/followup/redis-basic.txt)、[`redis-client-blocked.txt`](../../labs/prod-troubleshooting/evidence/followup/redis-client-blocked.txt)

未验证：Redis Cluster / Sentinel、缓存穿透与击穿、Java 客户端超时。

## 4. MAT 分析 heap dump

用与实验 01 相同的 `jvmlab.HeapOom`，`-Xmx32m`，保留 dump（约 19MB / 19333177 字节），再用 MAT 1.17 headless 解析。未打开 MAT 桌面 GUI。

当次结果：

- Leak Suspects：`jvmlab.HeapOom` 占 `15,729,312` 字节（`93.78%`），主要由 `byte[]` 构成
- 支配树第一名：`class jvmlab.HeapOom`，retained `15,729,312`（`93.78%`）
- 类直方图：`byte[]` shallow heap `16,081,680`
- Overview：used heap `16 MB`，对象 `26,068`，格式 hprof，JVM 21

证据目录：[`labs/prod-troubleshooting/evidence/followup/`](../../labs/prod-troubleshooting/evidence/followup/)  
dump 本身不入库。

## 仍未验证

- 生产流量下的 MySQL、主从延迟、执行计划突变
- Redis 集群与 Java 应用侧超时
- MAT GUI 里手工点支配树 / GC Root
- 公司 APM
