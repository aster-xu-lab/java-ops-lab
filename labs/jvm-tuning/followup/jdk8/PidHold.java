package followup.jdk8;

import java.lang.management.ManagementFactory;
import java.util.ArrayList;
import java.util.List;

/**
 * JDK 8 诊断辅助：原 07 实验使用 ProcessHandle（JDK 9+），这里用 RuntimeMXBean 打印 PID。
 * 不改原实验源码。
 */
public final class PidHold {
    private static final List<byte[]> HELD = new ArrayList<byte[]>();

    public static void main(String[] args) throws Exception {
        int holdMib = args.length > 0 ? Integer.parseInt(args[0]) : 12;
        int sleepSec = args.length > 1 ? Integer.parseInt(args[1]) : 18;
        for (int i = 0; i < holdMib; i++) {
            byte[] b = new byte[1024 * 1024];
            b[0] = 1;
            HELD.add(b);
        }
        String name = ManagementFactory.getRuntimeMXBean().getName();
        String pid = name.contains("@") ? name.substring(0, name.indexOf('@')) : name;
        System.out.println("PID=" + pid);
        System.out.println("held_mib=" + HELD.size());
        System.out.flush();
        Thread.sleep(sleepSec * 1000L);
        System.out.println("exit held=" + HELD.size());
    }
}
