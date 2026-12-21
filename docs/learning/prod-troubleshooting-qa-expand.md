# 学习留痕：线上排查面试题加厚

- 日期：2026-12-21（Asia/Shanghai）
- 仓库：`aster-xu-lab/java-ops-lab`
- 基线：`main`（`57aed22`）
- 分支：`cursor/prod-troubleshooting-qa-expand-bc0b`
- PR：https://github.com/aster-xu-lab/java-ops-lab/pull/7
- 合并：2026-12-21 11:07（Asia/Shanghai），合并提交 `7b8b3a3418e5716d9e8957064771a9ffe787739d`
- CI：10 项通过，无合并冲突
- 改动文件：`docs/prod-troubleshooting/interview-qa.md`
- 未改：实验代码、场景手册、命令速查。当时未改根 `README.md`。

## 已验证事实

把线上排查面试题从 16 道主问题加厚到与 JVM、CI/CD 题库相近的密度：

| 口径 | 加厚前 | 加厚后 |
|------|--------|--------|
| 主问题 | 16 | 46 |
| 新增主问题 | — | 30 |
| 追问条目 | 47 | 74 |
| 文档行数 | 254 | 573 |

对照密度：JVM 面试题 `docs/jvm-tuning/interview.md` 约 49 道、332 行；CI/CD 面试题 `labs/java-cicd/docs/interview.md` 45 道、403 行。排查题库主问题数已落到同一量级；行数更多，是因为答案要对照实验栈帧、日志原文和限制。

覆盖原有 12 个场景（含 S02b / S03b），并补了：定界顺序、管理端口、nid 进制、命令顺序、各场景止血/根治、综合交叉现场、实验边界。

数字只引用仓库里已落盘的验证证据 `labs/prod-troubleshooting/evidence/verified/`，以及学习留痕 `docs/learning/prod-troubleshooting.md`。本次加厚没有重跑 `verify-all.sh`，也没有编造未跑过的生产数字。

口述时可用、且证据里能对上的形态：

- S01：`top -H` 热点约 97% CPU，栈在 `FaultController.cpu`；同一次 `process.cpu.usage=0.0`
- S02：8×8MB 后 `leakBytes=67108864`；histo 第一名 `[B`；当次默认 384m 堆上 FGC 仍为 0
- S02b：`-Xmx64m` 出现 `Java heap space`，dump 约 87MB
- S03：`bizActive=2`、`bizQueue=4`，Tomcat 停在 `FutureTask.get`，`biz-pool-*` 在 sleep
- S03b：`tomcat.threads.busy=10.0`，栈在 `RestTemplate` → `Net.poll`，状态常见 `RUNNABLE`
- S04：`active=2.0`、`pending=6.0`，日志原文 `total=2, active=2, idle=0, waiting=4`
- S05：delay 2.5s 仍 200；delay 9s 约 8s 后 504 `Read timed out`
- S06：索引 9ms、扫描 49ms、可控慢 SQL 801ms；扫描差距不能当生产大表结论
- S07 / S08：死锁关键字 vs `BLOCKED=9` 且请求仍 200
- S09：SerialGC 96m 下旁路 P99 从约 2.1ms 升到约 319.5ms，Full Pause 约 80～108ms
- S10：access 日志区分 fast 2ms 与 slow 602ms
- S11：共享下游 A/B 一起慢；只打 A 时 A 约 637.8ms、B 约 3.6ms
- S12：止血前约 2504ms 且 200；`fastFail=true` 约 403～406ms 返回 504；下游恢复后 15ms

## 未验证 / 限制

- 本次只改文档，没有重跑实验脚本。
- 加厚当时，原 12 场景实验仍无真实 MySQL / Redis / MQ、无 Docker/K8s、无 MAT、无 Metaspace / 直接内存 / 磁盘满复现。后来补跑见 `docs/learning/unverified-followup.md`；Redis Cluster 与 Kubernetes 见对应学习留痕。

## 简历表述（仅使用已验证事实）

在 java-ops-lab 把线上排查面试题从 16 道主问题扩到 46 道，并补追问；答案对照本地 12 个故障注入场景的 jstack、池指标、GC 日志和访问日志，区分止血与根治，且不把实验毫秒数写成生产收益。

不要写：未发生的生产故障处理、未测量的 P99 下降比例、未接入的 Prometheus/K8s 成果。

## 相关路径

- 面试题：`docs/prod-troubleshooting/interview-qa.md`
- 原模块学习留痕：`docs/learning/prod-troubleshooting.md`
- 验证证据：`labs/prod-troubleshooting/evidence/verified/`
