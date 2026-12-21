package jvmlab;

import java.lang.management.ManagementFactory;
import java.util.ArrayList;
import java.util.List;

/**
 * 握住一块堆内存并睡眠，方便对存活进程跑 jstat / jcmd / jmap。
 * 参数：holdMib sleepSeconds
 * PID 用 RuntimeMXBean，JDK 8 与更新版本都能编译。
 */
public final class HoldMemory {
    private static final List<byte[]> HELD = new ArrayList<>();

    static String currentPid() {
        String name = ManagementFactory.getRuntimeMXBean().getName();
        int at = name.indexOf('@');
        return at > 0 ? name.substring(0, at) : name;
    }

    public static void main(String[] args) throws Exception {
        int holdMib = args.length > 0 ? Integer.parseInt(args[0]) : 12;
        int sleepSec = args.length > 1 ? Integer.parseInt(args[1]) : 20;
        for (int i = 0; i < holdMib; i++) {
            byte[] b = new byte[1024 * 1024];
            b[0] = 1;
            HELD.add(b);
        }
        System.out.println("PID=" + currentPid());
        System.out.println("held_mib=" + HELD.size());
        System.out.flush();
        Thread.sleep(sleepSec * 1000L);
        System.out.println("exit held=" + HELD.size());
    }
}
