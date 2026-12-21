package followup.jdk8;

import java.lang.management.ManagementFactory;

/**
 * JDK 8 对照：原 06 实验使用 ProcessHandle / Thread.onSpinWait（JDK 9+）。
 * 行为与原实验相同：cpu 模式几乎不分配，gc 模式持续分配。
 */
public final class CpuVsGcJdk8 {
    private static volatile Object sink;

    public static void main(String[] args) throws Exception {
        String mode = args.length > 0 ? args[0] : "cpu";
        long durationMs = args.length > 1 ? Long.parseLong(args[1]) : 8000L;
        String name = ManagementFactory.getRuntimeMXBean().getName();
        String pid = name.contains("@") ? name.substring(0, name.indexOf('@')) : name;
        System.out.println("PID=" + pid);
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
