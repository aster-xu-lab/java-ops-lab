package jvmlab;

import java.util.ArrayDeque;
import java.util.Deque;

/**
 * 固定分配量 + 有界存活窗口，用来对比不同收集器的墙钟时间与 GC 停顿。
 * 参数：totalAllocations bytesPerObject liveWindow
 */
public final class PauseWorkload {
    public static void main(String[] args) {
        int total = args.length > 0 ? Integer.parseInt(args[0]) : 120_000;
        int bytes = args.length > 1 ? Integer.parseInt(args[1]) : 16 * 1024;
        int window = args.length > 2 ? Integer.parseInt(args[2]) : 256;

        Deque<byte[]> live = new ArrayDeque<>(window);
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
