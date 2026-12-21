# JVM 调优讲义

> 配合 [`labs/jvm-tuning`](../../labs/jvm-tuning/README.md)。先跑实验再背参数。

面试里 JVM 调优很少是「把 `-Xmx` 调大」。更常见的路径是：现象 → 哪一块内存 → GC 还是业务 → 证据 → 改一处 → 能回滚。

---

## 1. 运行时内存

HotSpot 进程里，面试常画的几块：

| 区域 | 线程共享？ | 典型内容 | 爆了常见症状 |
|------|------------|----------|--------------|
| 程序计数器 | 否 | 当前字节码位置 | 几乎不作为调优点 |
| 虚拟机栈 | 否 | 栈帧、局部变量、部分对象引用 | `StackOverflowError` |
| 本地方法栈 | 否 | native 帧 | 与栈类似，实现上常和虚拟机栈合在一起谈 |
| 堆 | 是 | 对象实例、数组 | `Java heap space` |
| 方法区 / 元空间 | 是 | 类元数据、运行时常量等 | `Metaspace` |
| 直接内存 | 是（进程级） | `DirectByteBuffer` 等堆外 | `Direct buffer memory` |

补充几块「不算进 `-Xmx`、但会算进进程 RSS」的：

- **Code Cache**：JIT 编译后的本地代码
- **线程栈总和**：线程数 × `-Xss`（再加 JVM 自己的线程）
- **GC / 编译器 / 符号** 等本地结构

容器里常见误判：监控看到内存接近 limit，但 `jcmd GC.heap_info` 堆并不满。这时要把堆外算进去，并核对 `-XX:MaxRAMPercentage`、是否识别 cgroup（`UseContainerSupport`）。

本模块实验机上的默认值用下面命令自己看，不要背别人笔记里的数字：

```bash
java -XX:+PrintFlagsFinal -version | grep -E 'MaxHeapSize|InitialHeapSize|MaxRAMPercentage|MaxMetaspaceSize|ThreadStackSize|MaxDirectMemorySize|UseG1GC'
```

注意：`MaxDirectMemorySize` 打印为 `0` 时，表示未显式指定，由 JVM 按约定推导（常见实现与最大堆相关），实验里应写成显式 `-XX:MaxDirectMemorySize=...`。

---

## 2. 类加载与对象

### 2.1 类加载过程

1. **加载**：读字节码，生成 `Class` 对象
2. **链接**：验证 → 准备（静态字段默认值）→ 解析（符号引用转直接引用，可延后）
3. **初始化**：执行 `<clinit>`，静态赋值和静态块

双亲委派：类加载请求先交给父加载器。目的是核心类由同一加载器定义，避免用户自己写一个 `java.lang.String`。打破委派的典型场景：SPI（线程上下文加载器）、热部署、部分容器的子优先。

**类卸载**的条件很苛刻：该类的 ClassLoader 不可达，且类的 Class 对象不可达。所以「自定义 ClassLoader + 缓存 Class / Loader」是元空间泄漏的经典模型。实验 02 就是这个模型。

### 2.2 对象怎么进堆

简化路径：`new` → 若逃逸分析未消除分配 → 优先 TLAB（线程本地分配缓冲）→ Eden → 活过若干次 Young GC 后晋升到老年代（G1 里是 Old Region；大对象可能直接进 Humongous Region）。

对象头（64 位、开启压缩指针时的常见印象）：

- Mark Word：哈希、GC 年龄、锁状态
- Klass Pointer：指向类元数据（压缩后更短）
- 数组还有长度字段
- 字段按对齐填充

面试说到「一个 `new Object()` 占多少字节」时，先声明：对齐、压缩指针、JVM 版本都会变，应用 JOL 或 `jol` 类工具实测，不要报一个死数字。

### 2.3 谁能回收

HotSpot 用**可达性分析**：从 GC Roots（栈上引用、静态字段、JNI、同步锁等）走不到的对象可回收。引用计数处理不了循环引用，不是 HotSpot 的主算法。

四种引用强度：强 > 软 > 弱 > 虚。软引用适合内存敏感缓存，但不能当泄漏的遮羞布。`finalize` 已过时，不要把它当资源释放方案。

---

## 3. GC 算法与收集器选型

### 3.1 三种基础算法

- **标记-清除**：快，但碎片多
- **标记-复制**：Young 区常用，存活少时划算，要预留空间
- **标记-整理**：老年代常用，减少碎片，移动对象有成本

分代假说：多数对象朝生夕死。所以 Young GC 频繁、成本相对可控；对象熬过多次回收才进老年代。

### 3.2 常见收集器（面试口径）

| 收集器 | 线程 | 目标印象 | 备注 |
|--------|------|----------|------|
| Serial | 单线程 | 简单、客户端/小堆 | Young 复制，Old 整理 |
| Parallel (Throughput) | 多线程 STW | 吞吐优先 | JDK 8 服务器常见默认之一（视版本/人体工程学） |
| CMS | 并发标记清除 | 低停顿 | **JDK 9 废弃，JDK 14 移除** |
| G1 | 分区、可预测停顿 | 平衡延迟与吞吐 | **JDK 9 起服务器默认** |
| ZGC | 并发、染色指针 | 超低停顿 | 大堆、延迟敏感；JDK 21 仍可用，分代 ZGC 需看版本开关 |
| Shenandoah | 并发整理 | 低停顿 | 是否内置取决于发行版 |

本仓库验证机 OpenJDK 21：`-XX:+UseG1GC` 为默认；Serial / Parallel / ZGC / Shenandoah 均可启动。

### 3.3 怎么选

先问三个问题：

1. **延迟**：P99 能否接受某次 STW？接口型服务通常更在意停顿。
2. **吞吐**：批处理、离线任务可以接受更长停顿换更少 GC 总开销。
3. **堆与 JDK**：小堆 Serial/Parallel 足够；中大堆且要控停顿，G1 是稳妥默认；堆很大且停顿目标很苛刻，再评估 ZGC。

不要一上来换收集器。很多「GC 问题」其实是泄漏、缓存无界、或堆相对 live set 太小。

G1 要点：

- 堆切成 Region，逻辑上仍有 Young/Old/Humongous
- Young GC 仍 STW；并发标记后做 Mixed GC
- `-XX:MaxGCPauseMillis` 是**目标**，不是硬实时保证
- 对象大于 Region 一半视为 Humongous，回收成本高

---

## 4. GC 日志阅读

JDK 9+ 用统一日志，不要再写 `-XX:+PrintGCDetails`（那是旧参数）。

推荐起步：

```bash
-Xlog:gc*:file=gc.log:time,uptime,level,tags:filecount=5,filesize=20m
```

读一行 Young GC 时按这个顺序问：

1. 这是 Young、Mixed、Full 还是并发阶段？
2. 回收前 → 回收后，整堆（或分区）降了多少？
3. 这次停顿多长？
4. 原因：Allocation Failure、G1 Evacuation Pause、Metadata GC Threshold、System.gc 等
5. 若回收后占用几乎不降，怀疑 live set 太大或泄漏

实验 04 会生成真实日志。把 `Pause` 行数、最大停顿自己算一遍，再去对 `jstat`。

判断泄漏的日志形态（经验，不是定理）：Full GC 之后老年代仍一阶一阶上台阶，最终 OOM 或长时间停顿。分配过快的形态：Young GC 很密，但每次回收后占用能掉下来。

---

## 5. 堆与元空间

### 5.1 堆

- `-Xms` / `-Xmx`：初始 / 最大堆。生产常设成相等，减少运行期扩缩堆带来的抖动；代价是启动就占住。
- Young 大小影响 Young GC 频率和单次成本。G1 下更多是自适应，不要照搬 CMS 时代的 `-Xmn` 口诀。
- 堆不是越大越好：更大的堆可能降低 GC 频率，但单次回收、Full GC、以及容器被杀的风险都要重新评估。

### 5.2 元空间

JDK 8 起永久代移除，类元数据放到本地内存的 **Metaspace**。

- `-XX:MetaspaceSize`：触发元空间 GC 的水位（高水位），不是「一启动就占这么多」
- `-XX:MaxMetaspaceSize`：上限；不设则理论上可涨到耗尽本地内存
- 开启压缩类指针时还有 **Compressed class space**，它耗尽会报 `Compressed class space`

热部署、大量动态代理、错误的 ClassLoader 缓存，都会让元空间只增不减。

---

## 6. 直接内存

`ByteBuffer.allocateDirect`、部分 Netty `ByteBuf`、JNI，走堆外。回收依赖 Cleaner / 虚引用，**不**等于 Young GC 一来就立刻还 OS。堆还很空时，直接内存仍可能 OOM。

排查：

- 错误信息是否 `Direct buffer memory`
- NMT 或进程 RSS 与 heap 的差
- 是否未限制 `MaxDirectMemorySize`
- 业务是否池化、是否泄漏 ByteBuf（Netty 的 `release`）

实验 03 用显式上限把现象做出来。

---

## 7. OOM 与 Error 类型

先看完整报错字符串，不要只看 `OutOfMemoryError` 四个字。

| 信息 | 方向 |
|------|------|
| `Java heap space` | 堆不够或堆内泄漏 / 一次加载过大 |
| `GC overhead limit exceeded` | 98% 时间在 GC、回收效果极差（HotSpot 保护） |
| `Metaspace` | 类元数据 |
| `Compressed class space` | 压缩类空间 |
| `Direct buffer memory` | 直接内存 |
| `unable to create native thread` | 线程数、栈、pid/线程上限、本地内存 |
| `Requested array size exceeds VM limit` | 数组长度非法或过大 |

`StackOverflowError` 是 Error，但**不是** OOM。深度递归、`-Xss` 过小会触发。实验 09。

`unable to create native thread` 本模块没有做成默认实验：它依赖机器的 `ulimit`、pid 上限，容易把环境打挂。面试讲清条件和风险即可。

---

## 8. 停顿与吞吐取舍

- **吞吐**：业务时间 / (业务时间 + GC 时间)
- **停顿**：一次 STW 有多长；用户感知的是尾延迟
- **频率**：停顿短但极密，CPU 和尾延迟一样难看

调参时三者会互相拆台。例如为了缩短单次 Young 停顿把 Young 收得很小，结果 Young GC 变得极勤，CPU 被 GC 吃掉。

实验 05 只提供同一微基准下的对照方法。生产决策必须看业务 P99、错误率、GC 日志，而不是微基准谁赢。

---

## 9. CPU 高与频繁 GC 怎么区分

同时看三件事：

1. **进程 CPU**：`top` / `pidstat`
2. **GC 计数与耗时**：`jstat -gcutil <pid> 1000`，看 `YGC` `FGC` `GCT` 是否跟着涨
3. **忙线程是谁**：`top -H -p <pid>`，把 nid 转成十六进制，对上 `jstack` 里的 `nid=0x...`

分流：

- CPU 高 + GCT 明显涨 + GC 线程靠前 → 先当 GC 问题
- CPU 高 + YGC 几乎不动 + 业务线程在跑计算/正则/序列化 → 先当业务热点
- CPU **不**高但延迟高 → 更像阻塞、锁、下游慢；GC 仍要扫一眼排除，但不是第一假设

实验 06 用两种模式把「YGC 涨」和「纯计算」拆开。

---

## 10. 常用诊断命令

顺序建议：先影响小的，再上重的。

```bash
jps -l
jstat -gcutil <pid> 1000 10
jcmd <pid> VM.flags
jcmd <pid> GC.heap_info
jcmd <pid> Thread.print
jmap -histo <pid> | head
```

慎用：

- `jmap -histo:live`、`jcmd GC.run`：会触发 Full GC
- `jmap -dump` / `jcmd GC.heap_dump`：停顿 + 磁盘
- NMT：需启动加 `-XX:NativeMemoryTracking=summary|detail`，有开销

`jstat -gcutil` 常用列：`E` Eden，`O` 老年代，`M` 元空间，`YGC`/`FGC` 次数，`YGCT`/`FGCT`/`GCT` 时间。列含义以当前 JDK 的表头为准。

容器里工具链大版本尽量和运行时一致。

---

## 11. 参数调整的依据与回滚

### 11.1 什么时候才动参数

先排除：代码泄漏、无界缓存、一次查出过多数据、下游超时导致堆积、容器 limit 小于堆+堆外。这些不修，调参只是延期。

有证据再动：

- Young GC 过频且每次回收效果好 → 可能堆/Young 相对分配速率偏小
- 停顿超标且 live set 合理 → 评估收集器或停顿目标
- 元空间持续涨 → 先查 ClassLoader，而不是只加 `MaxMetaspaceSize`
- 容器 OOMKilled 但 heap 不满 → 加总堆外，或下调 `-Xmx` 给堆外留空

### 11.2 怎么改

- 一次只改一类
- 保留基线参数全文（启动脚本、K8s env、配置中心都算）
- 金丝雀或单实例，对比同一时段的 P99、GC、错误率
- 不把「网上抄来的 20 个参数」整包贴上

### 11.3 怎么回滚

回滚 = 把启动参数恢复成基线并重启进程（JVM 大部分堆参数不能热改到「当没发生过」）。`jcmd VM.set_flag` 只能动少数 manageable 标志，不能当发版回滚方案。

实验 08 把「基线 → 只改堆 → 再跑回基线」做成可重复步骤。

---

## 12. 建议的口述结构（2～3 分钟）

1. 我先分清是堆、元空间、直接内存还是栈。
2. 用 GC 日志和 `jstat` 看是泄漏形态还是分配过快。
3. CPU 高时用 GC 时间和线程栈判断是不是 GC 线程在忙。
4. 收集器按延迟/吞吐/JDK 选，G1 是当前常见默认。
5. 调参必须有基线、单变量、可回滚；根因在代码时不靠加堆硬扛。
