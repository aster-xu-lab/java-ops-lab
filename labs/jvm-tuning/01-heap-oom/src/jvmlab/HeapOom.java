package jvmlab;

import java.util.ArrayList;
import java.util.List;

/**
 * 持续把 1MiB 数组放进静态可达集合，直到堆无法再分配。
 * 预期：java.lang.OutOfMemoryError: Java heap space
 */
public final class HeapOom {
    private static final List<byte[]> HELD = new ArrayList<>();

    public static void main(String[] args) {
        int chunkMb = args.length > 0 ? Integer.parseInt(args[0]) : 1;
        int chunk = chunkMb * 1024 * 1024;
        try {
            while (true) {
                HELD.add(new byte[chunk]);
                System.out.println("held_chunks=" + HELD.size() + " approx_mib=" + (HELD.size() * chunkMb));
            }
        } catch (OutOfMemoryError e) {
            // 先丢掉握住的数组，给打印错误留一点堆
            HELD.clear();
            System.err.println("CAUGHT " + e);
            System.exit(2);
        }
    }
}
