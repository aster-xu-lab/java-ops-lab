# 实验 05：停顿与吞吐对比

## 目的

同一负载、同一堆（64m），分别用 Serial / Parallel / G1，记录墙钟时间和 Pause 统计。用来建立「收集器是取舍，不是排行榜」的手感。

## 命令

```bash
cd labs/jvm-tuning/05-pause-throughput
./run.sh
```

## 预期

- 三个收集器都跑完
- 每个收集器的 GC 日志都能解析到 Pause
- `out/compare.txt` 含 `wall_ms`、`pause_count`、`pause_sum_ms`、`pause_max_ms`

**不要**把某一次谁的 max pause 更小写成普遍结论。堆小、负载是分配密集型微基准，和生产延迟目标不是一回事。
