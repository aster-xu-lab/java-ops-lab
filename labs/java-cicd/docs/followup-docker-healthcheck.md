# 补充验证：Docker 与 HEALTHCHECK 等到 healthy

日期：2026-12-21（Asia/Shanghai）  
未改原 Dockerfile、流水线和 `local-verify.sh`。

## 环境

- Docker 29.1.3，Compose 2.40.3
- 本环境 PID 1 不是 systemd，`dockerd` 为手工拉起
- `hello-world` 能拉取并运行

## CI/CD 镜像

```bash
cd labs/java-cicd/app
docker build -t cicd-demo:followup .
docker run -d --name cicd-demo-followup \
  -e SPRING_PROFILES_ACTIVE=prod \
  -e APP_API_TOKEN=followup-dummy-token \
  -e GIT_SHA=local-followup \
  -p 18080:8080 \
  cicd-demo:followup
```

构建成功。HEALTHCHECK 仍是镜像里的：

`HEALTHCHECK --interval=10s --timeout=3s --start-period=40s --retries=5`

当次时间线（UTC，对应上海时间 10:30）：

| 时刻 | Health | readiness | liveness |
|------|--------|-----------|----------|
| 启动后立刻 | starting | 000 | 000 |
| 约 5 秒 | starting | 200 | 200 |
| 约 10 秒 | **healthy** | 200 | 200 |

`docker inspect`：`Status=healthy`，`FailingStreak=0`，探测输出 `{"status":"UP"}`。  
`/api/version`：`apiTokenConfigured=true`，profile `prod`。

证据：[`labs/java-cicd/evidence/followup/`](../evidence/followup/)

说明：HTTP readiness 先于 Docker `healthy`。上次 GitHub Actions 只确认了 readiness，当时 Health 仍是 `starting`。这次等到了 `healthy`。Docker 在 `start-period` 内若探测已成功，也可以提前变为 healthy，不必等到 40 秒结束。

## 仍未验证

- Kubernetes 探针（K8s 不读 Dockerfile HEALTHCHECK）
- Jenkins
- 生产密钥系统
