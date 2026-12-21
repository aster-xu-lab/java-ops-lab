package jvmlab;

import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.List;

/**
 * 分配堆外 DirectByteBuffer 并握住引用，触发直接内存上限。
 * 预期：java.lang.OutOfMemoryError: Direct buffer memory
 */
public final class DirectMemoryOom {
    private static final List<ByteBuffer> HELD = new ArrayList<>();

    public static void main(String[] args) {
        int chunkMb = args.length > 0 ? Integer.parseInt(args[0]) : 4;
        int chunk = chunkMb * 1024 * 1024;
        try {
            while (true) {
                HELD.add(ByteBuffer.allocateDirect(chunk));
                System.out.println("direct_chunks=" + HELD.size()
                        + " approx_mib=" + (HELD.size() * chunkMb));
            }
        } catch (OutOfMemoryError e) {
            System.err.println("CAUGHT " + e);
            System.exit(2);
        }
    }
}
