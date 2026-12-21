# Java CI/CD 学习留痕

- 日期：2026-12-21（Asia/Shanghai）
- 仓库：`aster-xu-lab/java-ops-lab`
- 分支：`cursor/java-cicd-interview-4e27`（从 `main` 新建）
- PR：https://github.com/aster-xu-lab/java-ops-lab/pull/2
- 合并：2026-12-21 10:22（Asia/Shanghai），合并提交 `b651276894d2ee6458c23027ee9ccf6163d99077`
- 模块路径：`labs/java-cicd/`

## 已验证事实

落地内容：

1. Maven Wrapper 工程 `cicd-demo`：单测、JaCoCo 行覆盖率门禁、Actuator 探针、dev/staging/prod 配置。
2. Gradle Wrapper 对照工程：同样跑测试和覆盖率门禁。
3. GitHub Actions：Maven/Gradle 构建缓存、报告与 JAR 上传、JAR 冒烟、Docker 冒烟、密钥形态扫描。
4. 分层 Dockerfile、滚动/蓝绿/金丝雀教学清单、Jenkins 对照稿。
5. 中文说明、排障手册、面试题（含追问）。

### 本地验证

环境：OpenJDK 21.0.13。本机安装的 Maven 3.8.7 用于生成 Wrapper；工程构建走 Maven Wrapper 3.9.9。验证环境当时没有 `docker` 命令。

| 步骤 | 结果 |
|------|------|
| `labs/java-cicd/app` 执行 `./mvnw -B verify` | 通过；8 个测试，失败 0 |
| JaCoCo 报告 | 行覆盖 38/40，指令覆盖 95%，分支覆盖 85%；默认门禁 0.70 通过 |
| `./gradlew --no-daemon check jar` | 通过；Gradle 报告行覆盖 11/11，指令 98%，分支 66% |
| `scripts/local-verify.sh` | 通过：Maven、Gradle、dev 冒烟、prod 无 Token 时 readiness HTTP 503、密钥扫描 |
| dev 冒烟 | liveness/readiness 为 UP；`/api/version` 返回 `version=1.0.0`、`gitSha=local`、`apiTokenConfigured=false` |
| prod + 演示 Token | readiness `{"status":"UP"}`，`apiTokenConfigured=true`（prod 不返回健康详情） |
| `scripts/demo-quality-gate-fail.sh` | 阈值改为 0.99 后 JaCoCo 报 `lines covered ratio is 0.95, but expected minimum is 0.99`，脚本确认门禁失败 |

上述覆盖率只描述这次样例工程的 JaCoCo 报告，不是生产系统指标。

### GitHub Actions 验证

提交 `8ee76fe3e0c872e07f1b71bd919a89a1a3ddf648` 上，PR 检查 10 项全部成功（push 与 pull_request 各跑一遍同一工作流）。抽查 pull_request 运行 `50712037118` 与 push 运行的 Docker 作业日志：

| 作业 | 结果 |
|------|------|
| Maven 构建与质量门禁 | 成功；JAR SHA-256 `821f2a2569122dab52f0acabb842594ab75909824687ea4e2147bba44edd189c` |
| Gradle 构建与质量门禁 | 成功 |
| 仓库密钥痕迹扫描 | 成功 |
| 无 Docker 冒烟（JAR + 健康检查） | 成功；liveness/readiness 为 UP；`gitSha` 为 `4cc4ec6159c11c782a7f8ef140b881091c6a9c23`（pull_request 事件里的 `GITHUB_SHA` 是合并提交，不是分支头） |
| Docker 镜像构建与健康检查 | 成功；日志出现 `readiness UP`；prod 下 `apiTokenConfigured=true`。仓库未配置 Secret `APP_API_TOKEN`，流水线使用演示值 |

Docker 作业在就绪检查通过后立刻读取容器健康状态，当时为 `starting`，因为 HEALTHCHECK 仍在 `start-period` 内。因此这次验证确认的是 HTTP readiness，不是 HEALTHCHECK 已经变成 `healthy`。

## 未验证

- 本地 Docker 镜像构建：编写环境没有 Docker；镜像构建与容器 readiness 已在 GitHub Actions runner 上通过。
- 容器 HEALTHCHECK 最终变为 `healthy`：冒烟步骤没有等到 `start-period` 结束。
- `deploy/*.yaml` 未对任何集群执行 `kubectl apply`。
- `ci/Jenkinsfile` 未在 Jenkins 上运行。
- 未接入真实制品库、配置中心、密钥管理系统或生产发布审批。
- 教学用 `scan-secrets.sh` 只覆盖少数密钥形态。

## 简历表述（仅使用已验证事实）

可写：

- 在 `java-ops-lab` 落地 Java CI/CD 练习模块：Maven/Gradle Wrapper、单元测试与 JaCoCo 门禁、多环境配置、健康检查与 GitHub Actions 流水线定义。
- 本地跑通构建、门禁、JAR 冒烟和“prod 缺密钥则就绪失败”的负例；GitHub Actions 上 Maven/Gradle 门禁、JAR 冒烟和 Docker 镜像 readiness 检查通过。集群发布与 Jenkins 仍未执行。
- 整理覆盖构建缓存、制品版本、发布策略、回滚、排障、权限审计的面试问答。

不要写：

- 未经验证的耗时下降、故障率、生产集群发布次数。
- 把教学清单说成已经在 Kubernetes 或 Jenkins 上落地。
- 把样例覆盖率说成线上质量指标。

## 相关路径

- 仓库说明：`labs/java-cicd/README.md`
- 流水线：`.github/workflows/java-cicd.yml`
- 面试题：`labs/java-cicd/docs/interview.md`
- 排障：`labs/java-cicd/docs/troubleshooting.md`
- 本地验证脚本：`labs/java-cicd/scripts/local-verify.sh`
