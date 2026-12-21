# JVM 调优面试模块

面向后端面试的中文材料：先建立运行时与 GC 的因果，再用本地实验把现象钉死。

## 阅读顺序

1. [讲义](./lecture.md) — 运行时内存、类加载与对象、GC、日志、OOM、停顿/吞吐、诊断、调参回滚
2. [实验](../../labs/jvm-tuning/README.md) — 至少把 01～08 亲手跑一遍
3. [面试题与参考答案](./interview.md) — 含追问
4. [口述检查清单](./checklist.md)
5. [JDK 8 原脚本、ZGC / Shenandoah、MAT 桌面界面](./jdk8-and-low-pause-gc.md)

## 和仓库其它材料的关系

`main` 上已有 Java CI/CD、JVM 调优、线上排查和线程池打满 Lab。线程池打满演练见 [`labs/drill-01-thread-pool/`](../../labs/drill-01-thread-pool/README.md)，本模块不依赖它。

## 口径

- 以 HotSpot、JDK 8～21 常见行为为主；具体默认值以 `java -XX:+PrintFlagsFinal -version` 为准
- 本机验证环境：OpenJDK 21 与 OpenJDK 8；收集器对照见补充说明
- 不把微基准的毫秒数说成生产 SLA
