# java-ops-lab

Java 生产运维与面试练习仓库。

## 模块

| 模块 | 路径 | 说明 |
|------|------|------|
| Java CI/CD | [`labs/java-cicd/`](labs/java-cicd/README.md) | 构建缓存、质量门禁、制品、镜像分层、配置密钥、发布回滚、健康检查与面试题 |
| JVM 调优 | [`docs/jvm-tuning/`](docs/jvm-tuning/README.md) | 讲义、面试题、本地实验 `labs/jvm-tuning/` |

## 本地快速验证 CI/CD 模块

需要 JDK 21。无 Docker 时仍可跑 Maven / Gradle / JAR 冒烟：

```bash
chmod +x labs/java-cicd/scripts/*.sh
./labs/java-cicd/scripts/local-verify.sh
```

流水线定义见 [`.github/workflows/java-cicd.yml`](.github/workflows/java-cicd.yml)。
