# 流水线说明

## 目标

一次提交后自动完成：检出 → 构建 → 单测 → 覆盖率门禁 → 打包 → 冒烟。失败则阻断后续发布动作。

## GitHub Actions 作业

工作流：仓库根目录 `.github/workflows/java-cicd.yml`

| 作业 | 做什么 | 失败意味着什么 |
|------|--------|----------------|
| `maven-build` | `./mvnw -B verify`，上传 JAR 与 JaCoCo 报告 | 编译、测试或行覆盖率低于 70% |
| `gradle-build` | `./gradlew check jar` | Gradle 对照工程门禁失败 |
| `local-smoke` | 下载 JAR，dev 启动，查 liveness/readiness/version | 包装成功但进程起不来或探针失败 |
| `docker-smoke` | `docker build` 后以 prod + Token 启动并查 readiness | 镜像、分层或容器启动有问题 |
| `secret-scan` | 扫描明显密钥形态 | 仓库出现私钥、云厂商 Access Key 等痕迹 |

权限默认 `contents: read`。缓存：`setup-java` 的 `cache: maven` / `cache: gradle`。

`docker-smoke` 读取可选 Secret `APP_API_TOKEN`；未配置时使用流水线内演示值 `ci-dummy-token`，仅用于就绪检查，不是生产密钥。

## 本地最小流水线

`scripts/local-verify.sh` 顺序执行 Maven、Gradle、JAR 冒烟、prod 缺密钥负例、密钥扫描。有 Docker 才构建镜像。

## 质量门禁

- Maven：测试失败，或 JaCoCo BUNDLE 行覆盖率低于 `jacoco.line.minimum`（默认 0.70）
- Gradle：`check` 依赖 `jacocoTestCoverageVerification`，行覆盖率同样 0.70
- 覆盖率是门禁之一，不能替代断言质量

## 制品与版本

- Maven 坐标：`com.javaops.lab:cicd-demo:1.0.0`
- Gradle 坐标：`com.javaops.lab:cicd-gradle-sample:1.0.0`
- 流水线额外记录 `GITHUB_SHA` 与 JAR 的 SHA-256
- 同一发布版本禁止覆盖；回滚靠上一份不可变制品，而不是重新 `latest`

## 镜像分层

`app/Dockerfile` 为多阶段：

1. JDK 阶段用 Wrapper 编译，再 `layertools` 拆出 dependencies / spring-boot-loader / snapshot-dependencies / application
2. JRE 阶段按层 COPY，依赖不变时只重建应用层
3. 非 root 用户 `appuser`，liveness 作 HEALTHCHECK

## 配置与多环境

| profile | 用途 | 健康详情 | Token |
|---------|------|----------|-------|
| dev | 本机与默认冒烟 | always | 不强制 |
| staging | 预发 | when_authorized | 建议配置 |
| prod | 生产形态 | never | 强制，否则 readiness DOWN |

## 发布与回滚（教学清单）

- 滚动：`deploy/k8s-rolling.yaml`，`maxUnavailable: 0`
- 蓝绿：`deploy/k8s-blue-green.yaml`，切 Service selector
- 金丝雀：`deploy/k8s-canary.yaml`，9:1 副本近似 10% 流量

回滚优先切回上一不可变镜像或上一颜色，同时核对配置与数据库变更是否可逆。

## 本环境限制

验证时若无 Docker / 无集群 / 无 Jenkins，以本地脚本 + GitHub Actions 为准，并在 PR 与学习留痕中分开写「已验证 / 未验证」。
