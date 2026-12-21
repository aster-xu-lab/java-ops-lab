package jvmlab;

import java.util.ArrayList;
import java.util.List;

/**
 * 握住一块堆内存并睡眠，方便对存活进程跑 jstat / jcmd / jmap。
 * 参数：holdMib sleepSeconds
 */
public final class HoldMemory {
    private static final List<byte[]> HELD = new ArrayList<>();

    public static void main(String[] args) throws Exception {
        int holdMib = args.length > 0 ? Integer.parseInt(args[0]) : 12;
        int sleepSec = args.length > 1 ? Integer.parseInt(args[1]) : 20;
        for (int i = 0; i < holdMib; i++) {
            byte[] b = new byte[1024 * 1024];
            b[0] = 1;
            HELD.add(b);
        }
        System.out.println("PID=" + ProcessHandle.current().pid());
        System.out.println("held_mib=" + HELD.size());
        System.out.flush();
        Thread.sleep(sleepSec * 1000L);
        System.out.println("exit held=" + HELD.size());
    }
}
