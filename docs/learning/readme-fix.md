# 学习留痕：过时说明修正

- 日期：2026-12-21（Asia/Shanghai）
- 仓库：`aster-xu-lab/java-ops-lab`
- 基线：`main`（`57aed22`，已含 CI/CD、JVM、线上排查、线程池 Lab）
- 分支：`cursor/fix-outdated-readme-e4cd`
- PR：https://github.com/aster-xu-lab/java-ops-lab/pull/5
- 合并：2026-12-21 11:07（Asia/Shanghai），合并提交 `b763f878e83b51cfd66422a84126830f9868357e`
- 范围：只改过时说明；未改业务代码。当时根 `README.md` 已列出四个模块和线程池 Lab，未改动。

## 已验证事实

各模块落地时，`main` 上还没有线程池 Lab，文档写成「只有本模块」「未合并 PR #1」。四个模块合入后，这些句子过时。本次把它们改成当时事实：`main` 已有 Java CI/CD、JVM 调优、线上排查、线程池打满 Lab（`labs/drill-01-thread-pool/`）。

检索关键词：`未合并`、`只有本模块`、`目前只有`、`PR #1`、`另一条`。改后仓库内已无「未合并」「只有本模块」「目前只有」命中。

### 改了哪些文件、改前改后要点

#### `docs/jvm-tuning/README.md`

- 改前：`` `main` 上目前只有本模块。线程池打满演练在另一条未合并分支 / PR 中，本模块不依赖它。 ``
- 改后：`` `main` 上已有 Java CI/CD、JVM 调优、线上排查和线程池打满 Lab。线程池打满演练见 `labs/drill-01-thread-pool/`，本模块不依赖它。 ``

#### `docs/prod-troubleshooting/README.md`

- 改前：独立 Lab 仍以未合并 PR #1 为准，本分支不修改该 PR。
- 改后：独立 Lab 已合入 `main`，路径为 `labs/drill-01-thread-pool/`。

#### `docs/prod-troubleshooting/limitations.md`

- 改前：明确没做的事项写成「修改未合并 PR #1」。
- 改后：写成「修改线程池打满 Lab（`labs/drill-01-thread-pool/`）」。

#### `docs/prod-troubleshooting/scenarios.md`

- 改前：S03b 现象写「思路对齐演练 01 与未合并 PR #1」。
- 改后：改为对齐演练 01 与 `labs/drill-01-thread-pool/`，仍写本模块独立实现。

#### `labs/prod-troubleshooting/README.md`

- 改前：和未合并 PR #1 的 Lab 相互独立，不读取、不修改该 PR 分支。
- 改后：和 `main` 上的 `labs/drill-01-thread-pool/` 相互独立；S03b 仍复用慢下游占满 Tomcat 线程的思路，本模块自带 `inventory-mock`。

#### `labs/prod-troubleshooting/scripts/verify-all.sh`

- 改前：S03b 注释写「思路对齐未合并 PR #1」。
- 改后：注释改为对齐 `labs/drill-01-thread-pool`。只改注释，脚本逻辑未动。

## 未改动

- 当时的根 `README.md`：已列出四个模块和线程池 Lab 路径，表述正确。
- Java 业务代码、实验脚本逻辑、CI 配置。
- `docs/jvm-tuning/interview.md` 里「尚未回收的垃圾」是 GC 术语，不是仓库状态说明。

## 简历表述（仅使用已验证事实）

- `main` 在该次修正后同时有 CI/CD、JVM 调优、线上排查、线程池打满 Lab。
- 线上排查 S03b 与线程池 Lab 思路相同，实现相互独立，各自带 `inventory-mock`。
- 文档里的分支/PR 状态会过期；合入后应改成路径和模块关系，不要继续写「未合并」。

## 相关路径

- `docs/jvm-tuning/README.md`
- `docs/prod-troubleshooting/README.md`
- `docs/prod-troubleshooting/limitations.md`
- `docs/prod-troubleshooting/scenarios.md`
- `labs/prod-troubleshooting/README.md`
- `labs/prod-troubleshooting/scripts/verify-all.sh`
