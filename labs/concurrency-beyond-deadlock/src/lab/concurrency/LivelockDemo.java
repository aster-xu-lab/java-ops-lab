package lab.concurrency;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.locks.LockSupport;

/**
 * 活锁：两名工人都保持“忙碌”，看见对方忙碌就放下工具重试。
 * 线程一直在跑，业务进度为 0。jstack 看不到 Java-level deadlock。
 */
public final class LivelockDemo {

    private static final AtomicBoolean STOP = new AtomicBoolean(false);
    private static final AtomicBoolean A_BUSY = new AtomicBoolean(true);
    private static final AtomicBoolean B_BUSY = new AtomicBoolean(true);
    private static final AtomicLong PROGRESS = new AtomicLong();
    private static final AtomicLong RETRIES = new AtomicLong();

    private LivelockDemo() {
    }

    public static void main(String[] args) throws Exception {
        Path statusFile = Path.of(args.length > 0 ? args[0] : "livelock-status.txt");
        Thread a = new Thread(new Worker(true), "livelock-worker-a");
        Thread b = new Thread(new Worker(false), "livelock-worker-b");
        a.start();
        b.start();

        Runtime.getRuntime().addShutdownHook(new Thread(() -> STOP.set(true), "livelock-stop"));

        while (!STOP.get()) {
            String line = "progress=" + PROGRESS.get()
                    + " retries=" + RETRIES.get()
                    + " aBusy=" + A_BUSY.get()
                    + " bBusy=" + B_BUSY.get();
            Files.writeString(statusFile, line + System.lineSeparator(), StandardCharsets.UTF_8);
            System.out.println(line);
            LockSupport.parkNanos(400_000_000L);
        }
        a.join(1000);
        b.join(1000);
    }

    private static final class Worker implements Runnable {
        private final boolean selfIsA;

        private Worker(boolean selfIsA) {
            this.selfIsA = selfIsA;
        }

        @Override
        public void run() {
            while (!STOP.get()) {
                setSelfBusy(true);
                // 看见对方忙碌就继续举着“忙碌”旗并重试。双方同时这样做，进度一直为 0。
                while (!STOP.get() && otherBusy()) {
                    RETRIES.incrementAndGet();
                    Thread.yield();
                    LockSupport.parkNanos(1_000_000L);
                }
                if (STOP.get()) {
                    break;
                }
                PROGRESS.incrementAndGet();
                setSelfBusy(false);
                LockSupport.parkNanos(1_000_000L);
            }
        }

        private void setSelfBusy(boolean busy) {
            if (selfIsA) {
                A_BUSY.set(busy);
            } else {
                B_BUSY.set(busy);
            }
        }

        private boolean otherBusy() {
            return selfIsA ? B_BUSY.get() : A_BUSY.get();
        }
    }
}
