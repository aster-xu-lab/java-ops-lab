# 实验 02：元空间与类加载器

## 目的

类元数据在元空间（本地内存），不在 Java 堆。ClassLoader 被集合握住时，它加载的类通常卸不掉。

## 命令

```bash
cd labs/jvm-tuning/02-metaspace
./run.sh
```

关键参数：`-XX:MetaspaceSize=16m -XX:MaxMetaspaceSize=16m`。

## 预期

- 标准错误含 `OutOfMemoryError: Metaspace`（少数环境可能是 `Compressed class space`）
- 标准输出能看到 `loaded=` 递增

## 和调优的关系

元空间 OOM 先查：动态生成类（CGLIB、反射膨胀）、热部署 ClassLoader 泄漏、`MaxMetaspaceSize` 是否设太小。堆 dump 往往看不出根因，要看类加载统计 / 元空间。
