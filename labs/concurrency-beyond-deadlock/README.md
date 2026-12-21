# 死锁以外的并发问题

线上排查模块已经覆盖死锁（jstack 末尾 `Found one Java-level deadlock`）和普通锁竞争（大量 `BLOCKED`）。本实验补三件面试常问、但栈特征不同的事：

| 编号 | 场景 | 线程在干什么 | jstack 上看什么 |
|------|------|----------------|-----------------|
| C1 | 活锁 | 一直重试，业务进度为 0 | 工人线程还在跑或短睡，**没有** deadlock |
| C2 | 线程饥饿 | 贪婪线程反复得锁，受害者很少得手 | `starve-victim` 多为 `WAITING`/`TIMED_WAITING` 停在 `park` |
| C3 | 错误锁顺序 | 一边 A→B，一边 B→A，第二次加锁超时重试 | 无 deadlock，但 `retries` 上升、墙钟变长 |

三个场景都**故意避免**做成死锁：活锁双方不互相永久持锁；饥饿是抢同一把非公平锁；错误锁顺序用立即返回的 `tryLock`，失败就释放再重试，避免形成“持有并等待”的环。若第二次改成无限期 `lock()`，jstack 会报 deadlock，那就回到线上排查模块的 S07。

和已有模块的关系：不修改 `labs/prod-troubleshooting/`。死锁对照仍看那边的 S07。

## 依赖

- 完整 JDK 21（需要 `javac`、`jstack`）
- `python3`（验证脚本截取线程栈）
- 不需要 Maven、Docker

## 最短路径

```bash
cd labs/concurrency-beyond-deadlock
chmod +x scripts/*.sh
./scripts/verify-all.sh
./scripts/cleanup.sh
```

`verify-all.sh` 会编译、复现、打 jstack，把证据写到 `evidence/verified/`，最后打印 `PASS/FAIL`。

## 分场景复现

### C1 活锁

```bash
./scripts/run-livelock.sh
# 另开终端
PID=$(cat .run/livelock.pid)
jstack "$PID"
cat .run/livelock-status.txt
./scripts/cleanup.sh
```

预期：

- 状态文件里 `progress=0`，`retries` 持续增加
- jstack **没有** `Found one Java-level deadlock`
- 能看到 `livelock-worker-a` / `livelock-worker-b`，栈在 `LivelockDemo$Worker.run`
- 工人会停在互相谦让的重试循环里，状态常见短 `TIMED_WAITING`（1ms 退避，避免把 CPU 打满）

### C2 线程饥饿

```bash
./scripts/run-starvation.sh
PID=$(cat .run/starvation.pid)
jstack "$PID"
cat .run/starvation-status.txt
./scripts/cleanup.sh
```

预期：

- `greedy` 明显高于 `victim`（验证脚本要求 greedy > victim × 20）
- 无 deadlock
- jstack 能看到 `starve-victim`；它经常停在 `ReentrantLock.lock` → `park`
- 贪婪线程可能正在临界区里，或刚释放又去抢锁

说明：调度器和机器负载会影响 victim 是否完全为 0。面试讲“长时间得不到 CPU 或锁”，不要把某一次的计数说成固定比例。

### C3 错误锁顺序导致长时间阻塞/重试

```bash
# 对照：统一先 A 后 B
java -cp out/classes lab.concurrency.WrongLockOrderDemo /tmp/ordered.txt ordered 40

# 故障：一边 A→B，一边 B→A
./scripts/run-wrong-order.sh wrong
PID=$(cat .run/wrong-order.pid)
jstack "$PID"
```

也可直接：

```bash
./scripts/verify-all.sh
```

预期：

- 两种模式最终 `success=80`（两个工人各 40 轮）
- 统一顺序 `retries=0`
- 错误顺序 `retries>0`，墙钟更长
- 错误顺序跑的过程中打 jstack：无 deadlock；工人多在重试循环、`tryLock` 失败后的退避，或短暂持有一把锁

若第二次加锁改成无限期 `lock()`，同样的反序就会变成死锁。本实验失败即释放再重试，专门演示“还没死锁、但已经长时间阻塞/重试”。

## 面试题

见 [docs/interview.md](docs/interview.md)。

## 已验证

见 `evidence/verified/verify-report.txt` 与 `verify-summary.txt`。数字只对当次运行有效。

## 限制

- 活锁用标志位互相谦让，不是分布式活锁，也不是网络重试风暴。
- 饥饿依赖非公平 `ReentrantLock` 和本机调度，victim 不一定每次都是 0。
- 错误锁顺序用立即失败的 `tryLock` 避免真死锁；生产里更常见的是反序 `synchronized` 直接死锁，或持锁做 RPC 造成长时间 `BLOCKED`。带超时但仍占着第一把锁去等第二把时，jstack 仍可能报 deadlock。
- 未演示读写锁写饥饿、线程池队列饿死、优先级反转（Linux 上 Java 优先级经常不生效）。
