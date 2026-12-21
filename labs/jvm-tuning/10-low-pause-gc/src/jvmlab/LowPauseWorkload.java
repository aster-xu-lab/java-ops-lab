package jvmlab;

import java.util.ArrayDeque;
import java.util.Deque;

/**
 * 与实验 05 同类的固定分配负载，用来对照 G1 与低延迟收集器。
 * 参数：totalAllocations bytesPerObject liveWindow
 */
public final class LowPauseWorkload {
    public static void main(String[] args) {
        int total = args.length > 0 ? Integer.parseInt(args[0]) : 80_000;
        int bytes = args.length > 1 ? Integer.parseInt(args[1]) : 16 * 1024;
        int window = args.length > 2 ? Integer.parseInt(args[2]) : 256;

        Deque<byte[]> live = new ArrayDeque<byte[]>(window);
        long checksum = 0;
        long t0 = System.nanoTime();
        for (int i = 0; i < total; i++) {
            byte[] b = new byte[bytes];
            b[0] = (byte) i;
            checksum += b[0];
            live.addLast(b);
            if (live.size() > window) {
                live.removeFirst();
            }
        }
        long ms = (System.nanoTime() - t0) / 1_000_000L;
        System.out.println("wall_ms=" + ms + " checksum=" + checksum + " live=" + live.size());
    }
}
