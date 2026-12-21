package jvmlab;

import java.util.ArrayDeque;
import java.util.Deque;

/** 与停顿对比类似的固定负载，用来比较「只改堆大小」前后的 GC 次数。 */
public final class TuneWorkload {
    public static void main(String[] args) {
        int total = args.length > 0 ? Integer.parseInt(args[0]) : 60_000;
        int bytes = args.length > 1 ? Integer.parseInt(args[1]) : 16 * 1024;
        int window = args.length > 2 ? Integer.parseInt(args[2]) : 128;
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
        System.out.println("wall_ms=" + ms + " checksum=" + checksum);
    }
}
