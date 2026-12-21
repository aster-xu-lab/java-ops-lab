# 实验 09：栈溢出

## 目的

区分 `StackOverflowError` 和各类 `OutOfMemoryError`。栈是每个线程一份，`-Xss` 控制深度，和堆 OOM 不是同一条路。

## 命令

```bash
cd labs/jvm-tuning/09-stack-overflow
./run.sh
```

## 预期

- 标准错误含 `StackOverflowError`
- 能看到递归深度（具体数字随 `-Xss` 和栈帧大小变化，不要背诵）
