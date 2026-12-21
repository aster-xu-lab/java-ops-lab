package lab.concurrency;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.locks.LockSupport;
import java.util.concurrent.locks.ReentrantLock;

/**
 * 线程饥饿：非公平锁下，多条贪婪线程反复抢锁；受害者线程长时间拿不到锁。
 * jstack 里受害者常见 WAITING / TIMED_WAITING，停在 park，而不是 deadlock。
 */
public final class StarvationDemo {

    private static final AtomicBoolean STOP = new AtomicBoolean(false);
    private static final ReentrantLock LOCK = new ReentrantLock(false);
    private static final AtomicLong GREEDY = new AtomicLong();
    private static final AtomicLong VICTIM = new AtomicLong();

    private StarvationDemo() {
    }

    public static void main(String[] args) throws Exception {
        Path statusFile = Path.of(args.length > 0 ? args[0] : "starvation-status.txt");
        int greedyThreads = args.length > 1 ? Integer.parseInt(args[1]) : 4;

        for (int i = 0; i < greedyThreads; i++) {
            Thread t = new Thread(StarvationDemo::greedyLoop, "starve-greedy-" + i);
            t.start();
        }
        Thread victim = new Thread(StarvationDemo::victimLoop, "starve-victim");
        victim.start();

        Runtime.getRuntime().addShutdownHook(new Thread(() -> STOP.set(true), "starvation-stop"));

        while (!STOP.get()) {
            String line = "greedy=" + GREEDY.get() + " victim=" + VICTIM.get();
            Files.writeString(statusFile, line + System.lineSeparator(), StandardCharsets.UTF_8);
            System.out.println(line);
            LockSupport.parkNanos(400_000_000L);
        }
    }

    private static void greedyLoop() {
        while (!STOP.get()) {
            LOCK.lock();
            try {
                GREEDY.incrementAndGet();
                // 临界区很短，但释放后立刻再抢。非公平锁允许插队。
                busySpin(8_000);
            } finally {
                LOCK.unlock();
            }
        }
    }

    private static void victimLoop() {
        while (!STOP.get()) {
            LOCK.lock();
            try {
                VICTIM.incrementAndGet();
            } finally {
                LOCK.unlock();
            }
            // 受害者每次得手后稍作停顿，更容易被贪婪线程再次插队。
            LockSupport.parkNanos(200_000L);
        }
    }

    private static void busySpin(int rounds) {
        long sink = 0;
        for (int i = 0; i < rounds; i++) {
            sink += i;
        }
        if (sink == Long.MIN_VALUE) {
            System.out.print("");
        }
    }
}
