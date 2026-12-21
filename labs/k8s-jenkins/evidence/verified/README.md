# 本次验证证据

采集时间：2026-12-21 约 10:49–10:58（Asia/Shanghai）。数字只对这次运行有效。

## Kubernetes

| 文件 | 内容 |
|------|------|
| `00-nodes.txt` | kind 节点 Ready |
| `01-original-yaml-dry-run.txt` | 原滚动清单替换占位符后的 server dry-run |
| `02-v1-ready.txt` | v1 副本、探针路径、修订 1 |
| `03-v1-probes.txt` | v1 liveness / readiness / version |
| `04-rolling-window.txt` | 滚动窗口新旧 Pod 并存 |
| `05-v2-ready.txt` | v2 副本与修订 2 |
| `06-v2-probes.txt` | v2 探针与 version `1.1.0` |
| `07-rollback-ready.txt` | 回滚后副本与修订 3 |
| `08-rollback-probes.txt` | 回滚后 version 回到 `1.0.0` |
| `demo-timeline.txt` | 脚本时间线 |

## Jenkins

| 文件 | 内容 |
|------|------|
| `jenkins-existing-build1-local-checkout-denied.txt` | 默认拒绝本地 `file://` 检出 |
| `jenkins-existing-build2-missing-timestamper.txt` | 缺少 Timestamper 时 `timestamps()` 失败 |
| `jenkins-existing-build3-success.txt` | 现有 Jenkinsfile 跑通日志 |
| `jenkins-existing-build3-api.json` | build 3 结果 |
| `jenkins-existing-build3-test-report.json` | 8 通过，0 失败 |
| `jenkins-summary.txt` | Jenkins 版本、插件、测试摘要 |
