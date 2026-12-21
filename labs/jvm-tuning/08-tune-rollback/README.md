# 实验 08：调参依据与回滚

## 目的

把调参收成可执行纪律：

1. 基线参数写成固定字符串（本实验：`-Xms32m -Xmx32m -XX:+UseG1GC`）
2. 一次只改一类（本实验只把堆改到 96m）
3. 同一负载对比 Pause 次数与墙钟
4. 无论候选是否更好，都再跑一轮基线，证明回滚路径可用

## 命令

```bash
cd labs/jvm-tuning/08-tune-rollback
./run.sh
```

## 预期

- `out/cases.txt` 有 baseline / candidate / rollback 三行
- 三轮都能解析到 Pause

候选堆更大时，Pause 次数**常常**下降，但不保证。以本次输出为准，面试时讲「先建基线、单变量、可回滚」，不要背一组万能参数。
