package jvmlab;

import java.util.ArrayList;
import java.util.List;

/**
 * 制造「短命对象为主 + 一小撮存活对象」的分配，便于在 GC 日志里看到 Young GC。
 * 参数：rounds objectsPerRound bytesPerObject liveKeep
 */
public final class GcLogWorkload {
    public static void main(String[] args) {
        int rounds = args.length > 0 ? Integer.parseInt(args[0]) : 40;
        int perRound = args.length > 1 ? Integer.parseInt(args[1]) : 80;
        int bytes = args.length > 2 ? Integer.parseInt(args[2]) : 64 * 1024;
        int liveKeep = args.length > 3 ? Integer.parseInt(args[3]) : 32;

        List<byte[]> live = new ArrayList<>();
        for (int r = 0; r < rounds; r++) {
            List<byte[]> tmp = new ArrayList<>(perRound);
            for (int i = 0; i < perRound; i++) {
                byte[] b = new byte[bytes];
                b[0] = (byte) (r + i);
                tmp.add(b);
                if (live.size() < liveKeep) {
                    live.add(b);
                }
            }
            // tmp 离开作用域后大部分对象应变为垃圾
        }
        long sink = 0;
        for (byte[] b : live) {
            sink += b[0];
        }
        System.out.println("done live=" + live.size() + " sink=" + sink);
    }
}
