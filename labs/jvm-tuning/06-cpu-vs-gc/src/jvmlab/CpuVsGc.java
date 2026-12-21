package jvmlab;

import java.lang.management.ManagementFactory;

/**
 * mode=cpu：纯计算，几乎不分配，用来对照「CPU 高但 GC 安静」。
 * mode=gc ：小对象不停分配且很快丢弃，用来对照「GC 频繁」。
 * 启动后打印 PID，并跑约 durationMs。
 * PID 用 RuntimeMXBean，JDK 8 与更新版本都能编译。
 */
public final class CpuVsGc {
    /** 防止 JIT 把「分配后立刻丢弃」优化掉，否则 GC 模式会看起来几乎不分配。 */
    private static volatile Object sink;

    static String currentPid() {
        String name = ManagementFactory.getRuntimeMXBean().getName();
        int at = name.indexOf('@');
        return at > 0 ? name.substring(0, at) : name;
    }

    public static void main(String[] args) throws Exception {
        String mode = args.length > 0 ? args[0] : "cpu";
        long durationMs = args.length > 1 ? Long.parseLong(args[1]) : 8000L;
        System.out.println("PID=" + currentPid());
        System.out.flush();
        long deadline = System.currentTimeMillis() + durationMs;
        if ("cpu".equals(mode)) {
            long x = 0;
            while (System.currentTimeMillis() < deadline) {
                x += 1;
            }
            System.out.println("cpu_done x=" + x);
        } else if ("gc".equals(mode)) {
            long n = 0;
            while (System.currentTimeMillis() < deadline) {
                byte[] b = new byte[32 * 1024];
                b[0] = (byte) n;
                sink = b;
                n++;
            }
            System.out.println("gc_done allocs=" + n + " sinkNull=" + (sink == null));
        } else {
            throw new IllegalArgumentException("mode 只能是 cpu 或 gc");
        }
    }
}
