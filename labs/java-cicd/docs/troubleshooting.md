# 流水线失败排查

先固定现场：哪次提交、哪个作业、哪一步、完整日志、是否缓存命中、是否只在 CI 失败。然后按层收敛。

## 1. 依赖下载失败

现象：`Could not resolve`、`Connection timed out`、Wrapper 下载失败。

排查：

1. 看失败 URL 是 Maven Central、Gradle 发行包，还是公司私服
2. 对比本机 `./mvnw -B verify` 能否复现
3. 检查是否误改 `distributionUrl`、镜像源或校验和
4. 缓存损坏时清 `~/.m2` / Gradle 缓存后重跑；不要一上来改业务代码

## 2. 编译失败

现象：`javac` 报错、`release 21` 不被识别。

排查：确认 CI 与本地都是 JDK 21；enforcer 会拒绝低于 21 的 JDK。看是语法错误还是注解处理失败。

## 3. 单测失败

现象：Surefire / Gradle Test 红灯。

排查：

1. 打开 `target/surefire-reports` 或 `build/reports/tests`
2. 区分断言失败、上下文起不来、端口占用、时区/时钟
3. 本模块 `ProdReadinessTest` 依赖 prod 且无 Token；若有人给测试进程注入了 `APP_API_TOKEN`，负例会失败

## 4. 覆盖率门禁失败

现象：`All coverage checks have been met` 没有出现，或 Gradle `jacocoTestCoverageVerification` 失败。

排查：先确认测试是否真的跑了；再看报告里未覆盖的类。`demo-quality-gate-fail.sh` 会把门槛抬到 99%，用来辨认「门禁红灯」而不是测试红灯。

## 5. 打包成功但冒烟失败

现象：JAR 已上传，`local-smoke` 超时或 readiness 非 UP。

排查：看进程日志、端口、profile、探针路径。prod 冒烟必须注入 `APP_API_TOKEN`。liveness 与 readiness 职责不同：前者失败会重启，后者失败只摘流量。

## 6. Docker 构建失败

现象：`docker-smoke` 在 `docker build` 失败。

常见原因：构建上下文缺 Wrapper、基础镜像拉取失败、构建阶段没有 `unzip`/`curl`、JAR 名与 Dockerfile 不一致。本模块 JAR 固定为 `cicd-demo-1.0.0.jar`。

## 7. 缓存导致的“假绿/假红”

- 假绿：缓存了旧依赖，但锁文件已变——本仓库用 `pom.xml` / Gradle wrapper 作为 cache key 输入
- 假红：缓存损坏。对比「禁用缓存重跑」是否恢复

## 8. 权限失败

现象：`Resource not accessible by integration`、无法读 Secret、无法推镜像。

排查：核对 `permissions`、Environment 保护规则、Secret 是否对 fork PR 可见。fork 来的 PR 默认拿不到仓库 Secret，这是安全设计。

## 9. 发布后才发现的失败

流水线绿不等于发布成功。继续查：新版本 readiness、错误率、依赖配置、数据库迁移是否可逆。回滚前先确认回滚目标的制品摘要与当时发布记录一致。

## 建议口述顺序

变更是什么 → 失败在构建 / 测试 / 门禁 / 冒烟 / 发布哪一层 → 证据 → 止血（阻断发布或回滚）→ 根治（修测试、修缓存、补探针、收权限）。
