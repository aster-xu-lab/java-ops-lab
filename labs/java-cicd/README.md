# Java CI/CD 面试模块

把「能讲」落成「能跑」：Maven/Gradle 构建与缓存、单测与质量门禁、制品版本、Docker 分层、配置与密钥、多环境、发布策略、回滚、健康检查、流水线排障、权限与审计。

## 目录

| 路径 | 作用 |
|------|------|
| `app/` | Spring Boot 示例服务（Maven Wrapper、分层 JAR、多环境配置、Actuator） |
| `gradle-sample/` | Gradle Wrapper 对照工程，演示另一套构建与缓存 |
| `.github/workflows/java-cicd.yml` | 可运行的 GitHub Actions 流水线 |
| `ci/Jenkinsfile` | Jenkins 对照稿，本环境未跑 Jenkins |
| `deploy/` | 滚动 / 蓝绿 / 金丝雀教学清单，未连接集群 |
| `scripts/local-verify.sh` | 本地最小流水线 |
| `docs/pipeline.md` | 流水线说明与限制 |
| `docs/troubleshooting.md` | 失败排查 |
| `docs/interview.md` | 面试题与参考答案（含追问） |

## 本地验证

前置：JDK 21。Maven/Gradle 使用 Wrapper，不必预装。

```bash
# 仓库根目录
chmod +x labs/java-cicd/scripts/*.sh
./labs/java-cicd/scripts/local-verify.sh
```

分步：

```bash
cd labs/java-cicd/app && ./mvnw -B verify
cd ../gradle-sample && ./gradlew --no-daemon check jar
../scripts/smoke-jar.sh ../app/target/cicd-demo-1.0.0.jar
../scripts/demo-quality-gate-fail.sh
```

## 环境约定

- 默认 profile：`dev`
- `staging` / `prod` 通过 `SPRING_PROFILES_ACTIVE` 切换
- 密钥只走环境变量 `APP_API_TOKEN`，示例见 `app/.env.example`
- `prod` 未配置 Token 时 `/actuator/health/readiness` 返回 503
- `/api/version` 只报告 Token 是否已配置，不回显值

## 限制

- 本模块编写时的验证环境可能没有 Docker，也没有 Kubernetes 集群
- 无 Docker 时：镜像构建、HEALTHCHECK、容器冒烟以 GitHub Actions `docker-smoke` 为准
- `deploy/*.yaml` 只用于讲解发布与回滚，未 `kubectl apply`
- `ci/Jenkinsfile` 未在 Jenkins 上执行
- 密钥扫描是教学脚本，覆盖面有限
