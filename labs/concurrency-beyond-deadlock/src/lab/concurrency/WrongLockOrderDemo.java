package lab.concurrency;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.locks.LockSupport;
import java.util.concurrent.locks.ReentrantLock;

/**
 * 错误锁顺序：一边先 A 后 B，一边先 B 后 A。
 * 第二次加锁用立即返回的 tryLock；失败则释放已持有的锁再重试。
 * 这样不会形成“持有并等待”的环，jstack 通常看不到 deadlock，但会长时间重试。
 * 统一成先 A 后 B 后，同样负载能较快完成。若第二次改成无限期 lock()，就会变成死锁。
 *
 * 参数：statusFile mode(ordered|wrong) rounds
 */
public final class WrongLockOrderDemo {

    private static final ReentrantLock LOCK_A = new ReentrantLock();
    private static final ReentrantLock LOCK_B = new ReentrantLock();
    private static final AtomicBoolean STOP = new AtomicBoolean(false);
    private static final AtomicLong SUCCESS = new AtomicLong();
    private static final AtomicLong RETRIES = new AtomicLong();

    private WrongLockOrderDemo() {
    }

    public static void main(String[] args) throws Exception {
        Path statusFile = Path.of(args.length > 0 ? args[0] : "lock-order-status.txt");
        String mode = args.length > 1 ? args[1] : "wrong";
        int rounds = args.length > 2 ? Integer.parseInt(args[2]) : 40;
        boolean ordered = "ordered".equals(mode);

        Thread t1 = new Thread(() -> runWorker(true, ordered, rounds), "order-worker-ab");
        Thread t2 = new Thread(() -> runWorker(false, ordered, rounds), "order-worker-ba");
        long started = System.currentTimeMillis();
        t1.start();
        t2.start();

        Runtime.getRuntime().addShutdownHook(new Thread(() -> STOP.set(true), "order-stop"));

        while (t1.isAlive() || t2.isAlive()) {
            writeStatus(statusFile, mode, started);
            LockSupport.parkNanos(200_000_000L);
        }
        t1.join();
        t2.join();
        writeStatus(statusFile, mode, started);
        System.out.println("done mode=" + mode
                + " success=" + SUCCESS.get()
                + " retries=" + RETRIES.get()
                + " elapsedMs=" + (System.currentTimeMillis() - started));
    }

    private static void writeStatus(Path statusFile, String mode, long started) throws Exception {
        String line = "mode=" + mode
                + " success=" + SUCCESS.get()
                + " retries=" + RETRIES.get()
                + " elapsedMs=" + (System.currentTimeMillis() - started);
        Files.writeString(statusFile, line + System.lineSeparator(), StandardCharsets.UTF_8);
        System.out.println(line);
    }

    private static void runWorker(boolean abFirst, boolean ordered, int rounds) {
        int done = 0;
        while (!STOP.get() && done < rounds) {
            boolean ok = ordered ? acquireOrdered() : (abFirst ? acquireAb() : acquireBa());
            if (ok) {
                SUCCESS.incrementAndGet();
                done++;
            } else {
                RETRIES.incrementAndGet();
                LockSupport.parkNanos(2_000_000L);
            }
        }
    }

    /** 统一顺序：永远先 A 后 B。 */
    private static boolean acquireOrdered() {
        LOCK_A.lock();
        try {
            holdBriefly();
            LOCK_B.lock();
            try {
                holdBriefly();
                return true;
            } finally {
                LOCK_B.unlock();
            }
        } finally {
            LOCK_A.unlock();
        }
    }

    /** 错误顺序一侧：先 A，再尝试 B。 */
    private static boolean acquireAb() {
        LOCK_A.lock();
        try {
            holdBriefly();
            if (!LOCK_B.tryLock()) {
                return false;
            }
            try {
                holdBriefly();
                return true;
            } finally {
                LOCK_B.unlock();
            }
        } finally {
            LOCK_A.unlock();
        }
    }

    /** 错误顺序另一侧：先 B，再尝试 A。 */
    private static boolean acquireBa() {
        LOCK_B.lock();
        try {
            holdBriefly();
            if (!LOCK_A.tryLock()) {
                return false;
            }
            try {
                holdBriefly();
                return true;
            } finally {
                LOCK_A.unlock();
            }
        } finally {
            LOCK_B.unlock();
        }
    }

    private static void holdBriefly() {
        LockSupport.parkNanos(15_000_000L);
    }
}
