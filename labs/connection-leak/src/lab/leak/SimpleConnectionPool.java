package lab.leak;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Deque;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.TimeUnit;

/**
 * 教学用小连接池：容量固定，借出后必须归还。
 * 用来演示“请求结束但连接没 close”如何把池耗尽。
 */
public final class SimpleConnectionPool {

    public static final class PooledConnection {
        private final int id;
        private final SimpleConnectionPool pool;
        private volatile boolean closed;
        private volatile String borrowerThread;
        private volatile String borrowStack;

        private PooledConnection(int id, SimpleConnectionPool pool) {
            this.id = id;
            this.pool = pool;
        }

        public int id() {
            return id;
        }

        public String borrowerThread() {
            return borrowerThread;
        }

        public String borrowStack() {
            return borrowStack;
        }

        public String query() {
            if (closed) {
                throw new IllegalStateException("connection already closed: " + id);
            }
            return "ok-from-conn-" + id;
        }

        /** 归还到池。重复 close 忽略。 */
        public void close() {
            pool.release(this);
        }
    }

    public static final class BorrowTimeoutException extends RuntimeException {
        public BorrowTimeoutException(String message) {
            super(message);
        }
    }

    private final int maxSize;
    private final long borrowTimeoutMs;
    private final Deque<PooledConnection> idle = new ArrayDeque<>();
    private final Map<PooledConnection, Boolean> active = new IdentityHashMap<>();
    private int waiting;

    public SimpleConnectionPool(int maxSize, long borrowTimeoutMs) {
        this.maxSize = maxSize;
        this.borrowTimeoutMs = borrowTimeoutMs;
        for (int i = 1; i <= maxSize; i++) {
            idle.addLast(new PooledConnection(i, this));
        }
    }

    public PooledConnection borrow() {
        long deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(borrowTimeoutMs);
        synchronized (this) {
            waiting++;
            try {
                while (idle.isEmpty()) {
                    long remainNs = deadline - System.nanoTime();
                    if (remainNs <= 0) {
                        throw new BorrowTimeoutException(
                                "Connection is not available, request timed out after "
                                        + borrowTimeoutMs + "ms (total=" + maxSize
                                        + ", active=" + active.size()
                                        + ", idle=" + idle.size()
                                        + ", waiting=" + waiting + ")");
                    }
                    TimeUnit.NANOSECONDS.timedWait(this, remainNs);
                }
                PooledConnection conn = idle.removeFirst();
                conn.closed = false;
                conn.borrowerThread = Thread.currentThread().getName();
                conn.borrowStack = shortStack();
                active.put(conn, Boolean.TRUE);
                return conn;
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                throw new BorrowTimeoutException("interrupted while waiting for connection");
            } finally {
                waiting--;
            }
        }
    }

    private void release(PooledConnection conn) {
        synchronized (this) {
            if (conn.closed) {
                return;
            }
            if (!active.containsKey(conn)) {
                return;
            }
            conn.closed = true;
            conn.borrowerThread = null;
            conn.borrowStack = null;
            active.remove(conn);
            idle.addLast(conn);
            notifyAll();
        }
    }

    public synchronized Map<String, Object> stats() {
        Map<String, Object> body = new java.util.LinkedHashMap<>();
        body.put("maxSize", maxSize);
        body.put("active", active.size());
        body.put("idle", idle.size());
        body.put("waiting", waiting);
        body.put("borrowTimeoutMs", borrowTimeoutMs);
        List<Map<String, Object>> holders = new ArrayList<>();
        for (PooledConnection conn : active.keySet()) {
            Map<String, Object> row = new java.util.LinkedHashMap<>();
            row.put("id", conn.id);
            row.put("borrowerThread", conn.borrowerThread);
            row.put("borrowStack", conn.borrowStack);
            holders.add(row);
        }
        body.put("holders", holders);
        return body;
    }

    public synchronized List<PooledConnection> snapshotActive() {
        return new ArrayList<>(active.keySet());
    }

    private static String shortStack() {
        StringBuilder sb = new StringBuilder();
        StackTraceElement[] stack = Thread.currentThread().getStackTrace();
        int kept = 0;
        for (StackTraceElement el : stack) {
            String cn = el.getClassName();
            if (cn.startsWith("java.lang.Thread") || cn.contains("SimpleConnectionPool")) {
                continue;
            }
            if (kept > 0) {
                sb.append(" <- ");
            }
            sb.append(el.getClassName()).append('.').append(el.getMethodName())
                    .append(':').append(el.getLineNumber());
            kept++;
            if (kept >= 6) {
                break;
            }
        }
        return sb.toString();
    }
}
