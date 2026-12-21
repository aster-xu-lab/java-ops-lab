# 学习留痕：并发、连接泄漏与发布回滚

- 日期：2026-12-21（Asia/Shanghai）
- 仓库：`aster-xu-lab/java-ops-lab`
- 基线：`main`（`57aed22`）
- 分支：`cursor/concurrency-leak-rollback-5197`
- PR：https://github.com/aster-xu-lab/java-ops-lab/pull/8
- 合并：2026-12-21 11:07（Asia/Shanghai），合并提交 `2f7e4e8248d9bf15c082f816039208184f6175ef`。CI 10 项通过。
- 范围：只新增三个独立实验目录；未改现有四个模块代码。当时未改根 `README.md`。

## 已验证事实

在已合并的四个模块之外，补了三组可本地复现的实验：

1. 死锁以外的并发问题：活锁、线程饥饿、错误锁顺序导致的长时间重试。
2. 连接泄漏：借出连接不归还，请求已经结束，池仍然耗尽。
3. 发布回滚实操：本机发布 1.1.0 再回到 1.0.0，并对照原地、蓝绿、滚动。

每个实验都有中文说明、复现命令、预期现象、面试题与参考答案。验证脚本实际跑通后，证据写进各实验的 `evidence/verified/`。

| 实验 | 仓库路径 | 一键验证 | 当次结果 |
|------|----------|----------|----------|
| 并发 | `labs/concurrency-beyond-deadlock/` | `./scripts/verify-all.sh` | `PASS=4 FAIL=0` |
| 连接泄漏 | `labs/connection-leak/` | `./scripts/verify-all.sh` | `PASS=5 FAIL=0` |
| 发布回滚 | `labs/release-rollback/` | `./scripts/verify-all.sh` | `PASS=4 FAIL=0` |

### 验证环境

- OpenJDK 21.0.13
- 完整 JDK：`javac`、`jstack`、`jar`
- curl、python3
- 本机无 Maven，三个实验都不依赖 Maven
- 未使用 Docker / Kubernetes

数字只对 2026-12-21 这次运行有效，复跑会变。不把这些计数写成生产收益。

验证时间约 2026-12-21 10:31（Asia/Shanghai）。

### 并发

证据：`labs/concurrency-beyond-deadlock/evidence/verified/verify-report.txt`

| 场景 | 当次看到的证据 |
|------|----------------|
| C1 活锁 | `progress=0`，`retries=2565`，`aBusy=true bBusy=true`；jstack 无 deadlock；工人栈在 `LivelockDemo$Worker.run`，状态 `TIMED_WAITING (parking)` |
| C2 饥饿 | `greedy=683821`，`victim=1483`；无 deadlock；`starve-victim` 停在 `ReentrantLock.lock` → `park` |
| C3 错误锁顺序 | 统一顺序 `success=80 retries=0 elapsedMs=2427`；错误顺序 `success=80 retries=104 elapsedMs=2824`；过程 jstack 无 deadlock |

第一次实现时踩过两个坑，已改掉再复测：

- 活锁工人看见对方忙碌后把自身 `busy` 清掉，对方就能前进，`progress` 涨到 3817。改成谦让期间继续举旗后，进度保持 0。
- 错误锁顺序用 `tryLock(40ms)` 时，双方各持一把再等另一把，jstack 仍打印 `Found one Java-level deadlock`。改成立即返回的 `tryLock()`，失败就释放再重试，才和“死锁以外”对齐。

### 连接泄漏

证据：`labs/connection-leak/evidence/verified/verify-report.txt`

| 步骤 | 当次看到的证据 |
|------|----------------|
| 正常借还 | `/api/ok` 后 `active=0 idle=3` |
| 泄漏三次 | `active=3 idle=0 leakedHeld=3`；holders 借出栈在 `LeakApp.leak:73` |
| 池耗尽 | `/api/ok` HTTP 503，正文 `Connection is not available, request timed out after 1500ms (total=3, active=3, idle=0, waiting=1)` |
| 等待取证 | `waiting=1`；jstack 业务线程 `TIMED_WAITING` 停在 `SimpleConnectionPool.borrow` |
| reset | 强制归还后 `/api/ok` 恢复，`active=0 idle=3` |

和线上排查 S04 的差别：S04 是慢 SQL 占着连接；本实验是请求已经返回，连接仍不归还。

### 发布回滚

证据：`labs/release-rollback/evidence/verified/verify-report.txt`

| 步骤 | 当次看到的证据 |
|------|----------------|
| 制品 | 1.0.0 SHA-256 `cb0d07890b2ddaa5d612c9675ec3b8ee4b449bb9d3a829244095c064d2edb53a`；1.1.0 SHA-256 `4f52126034c180e3455b7a9c3497649d8a51ee8d917b04d921a0141c0693ba93` |
| 原地 | `1.0.0` → `1.1.0` → 回滚后 `/api/version` 回到 `1.0.0` |
| 蓝绿 | 入口先蓝 `1.0.0`，切绿 `1.1.0`，再切回蓝 `1.0.0`；蓝实例切流期间未停 |
| 滚动 | 只替换 A 后，入口交替出现 `roll-a` 的 `1.1.0` 和 `roll-b` 的 `1.0.0`；滚回后两实例都是 `1.0.0` |

## 未验证 / 限制

- 无真实 JDBC、HikariCP、MySQL。
- 无 Kubernetes、无真实负载均衡、无数据库迁移回滚。
- 未演示读写锁写饥饿、分布式活锁、连接泄漏叠加慢 SQL。
- 饥饿比例随本机调度变化，victim 当次不是 0。

## 简历表述（仅使用已验证事实）

只覆盖已完成、已本地验证的工作：

> 在 java-ops-lab 新增三组可本地复现的面试实验：用 jstack 区分活锁、非公平锁饥饿和错误锁顺序重试；用教学连接池演示借出不归还导致池耗尽、等待超时，以及归还后恢复；用两份不可变 JAR 演示原地发布回滚，并用本机入口对照蓝绿切流回滚与滚动并存窗口。每组实验配有中文说明、复现命令和面试问答，本地验证脚本分别得到 4、5、4 项检查通过。

可补充的技能关键词：活锁、线程饥饿、锁顺序、jstack、连接泄漏、连接池、发布回滚、蓝绿、滚动发布。

不要写：

- 未发生的生产故障处理、未测量的线上收益。
- 把教学连接池说成已经在 HikariCP / MySQL 上验证。
- 把本机 TrafficProxy 说成已经在 Kubernetes 或 Nginx 上完成蓝绿/滚动发布。
- 把某一次的 greedy/victim 计数或毫秒数说成稳定指标。

## 相关路径

- 并发说明：`labs/concurrency-beyond-deadlock/README.md`
- 连接泄漏说明：`labs/connection-leak/README.md`
- 发布回滚说明：`labs/release-rollback/README.md`
- 面试题：`labs/concurrency-beyond-deadlock/docs/interview.md`、`labs/connection-leak/docs/interview.md`、`labs/release-rollback/docs/interview.md`
- 当次证据：各实验 `evidence/verified/`
