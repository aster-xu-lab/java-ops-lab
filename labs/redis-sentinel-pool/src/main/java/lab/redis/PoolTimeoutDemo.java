package lab.redis;

import org.apache.commons.pool2.impl.GenericObjectPoolConfig;
import redis.clients.jedis.DefaultJedisClientConfig;
import redis.clients.jedis.HostAndPort;
import redis.clients.jedis.Jedis;
import redis.clients.jedis.JedisPool;
import redis.clients.jedis.JedisPoolConfig;

import java.time.Duration;

/**
 * 对照 Jedis 连接池等待超时、连接超时、读超时和阻塞命令超时。
 *
 * 用法：
 *   ping &lt;host&gt; &lt;port&gt;
 *   pool-wait &lt;host&gt; &lt;port&gt; &lt;maxTotal&gt; &lt;maxWaitMs&gt;
 *   connect-timeout &lt;host&gt; &lt;port&gt; &lt;connectMs&gt;
 *   read-timeout &lt;host&gt; &lt;port&gt; &lt;soMs&gt; &lt;pauseMs&gt;
 *   blpop-block-timeout &lt;host&gt; &lt;port&gt; &lt;blockMs&gt;
 *   blpop-so-only &lt;host&gt; &lt;port&gt; &lt;soMs&gt;
 */
public final class PoolTimeoutDemo {

    private PoolTimeoutDemo() {
    }

    public static void main(String[] args) {
        if (args.length < 1) {
            System.err.println("需要子命令");
            System.exit(2);
        }
        String mode = args[0];
        switch (mode) {
            case "ping" -> ping(args);
            case "pool-wait" -> poolWait(args);
            case "connect-timeout" -> connectTimeout(args);
            case "read-timeout" -> readTimeout(args);
            case "blpop-block-timeout" -> blpopBlockTimeout(args);
            case "blpop-so-only" -> blpopSoOnly(args);
            default -> {
                System.err.println("未知子命令: " + mode);
                System.exit(2);
            }
        }
    }

    private static void ping(String[] args) {
        String host = args[1];
        int port = Integer.parseInt(args[2]);
        long start = System.nanoTime();
        try (JedisPool pool = pool(host, port, 2, 1000, 500, 500, 0);
             Jedis jedis = pool.getResource()) {
            String reply = jedis.ping();
            print("ping", "ok", start, "reply=" + reply
                    + " active=" + pool.getNumActive()
                    + " idle=" + pool.getNumIdle());
        } catch (Exception e) {
            printFail("ping", start, e);
            System.exit(1);
        }
    }

    private static void poolWait(String[] args) {
        String host = args[1];
        int port = Integer.parseInt(args[2]);
        int maxTotal = Integer.parseInt(args[3]);
        long maxWaitMs = Long.parseLong(args[4]);
        long start = System.nanoTime();
        try (JedisPool pool = pool(host, port, maxTotal, maxWaitMs, 500, 500, 0)) {
            Jedis first = pool.getResource();
            Jedis second = pool.getResource();
            System.out.println("borrowed maxTotal=" + maxTotal
                    + " active=" + pool.getNumActive()
                    + " idle=" + pool.getNumIdle());
            try {
                Jedis third = pool.getResource();
                third.close();
                print("pool-wait", "unexpected-success", start, "thirdBorrow=ok");
                System.exit(1);
            } catch (Exception e) {
                printFail("pool-wait", start, e);
            } finally {
                first.close();
                second.close();
            }
            try (Jedis jedis = pool.getResource()) {
                System.out.println("afterReturn ping=" + jedis.ping()
                        + " active=" + pool.getNumActive());
            }
        }
    }

    private static void connectTimeout(String[] args) {
        String host = args[1];
        int port = Integer.parseInt(args[2]);
        int connectMs = Integer.parseInt(args[3]);
        long start = System.nanoTime();
        try (JedisPool pool = pool(host, port, 1, 800, connectMs, connectMs, 0);
             Jedis jedis = pool.getResource()) {
            print("connect-timeout", "unexpected-success", start, "reply=" + jedis.ping());
            System.exit(1);
        } catch (Exception e) {
            printFail("connect-timeout", start, e);
        }
    }

    private static void readTimeout(String[] args) {
        String host = args[1];
        int port = Integer.parseInt(args[2]);
        int soMs = Integer.parseInt(args[3]);
        int pauseMs = Integer.parseInt(args[4]);
        long start = System.nanoTime();
        try (Jedis admin = new Jedis(host, port);
             JedisPool pool = pool(host, port, 2, 1000, 500, soMs, 0);
             Jedis jedis = pool.getResource()) {
            admin.clientPause(pauseMs);
            try {
                String reply = jedis.get("lab:pause");
                print("read-timeout", "unexpected-success", start, "reply=" + reply);
                System.exit(1);
            } catch (Exception e) {
                printFail("read-timeout", start, e);
            }
        }
    }

    private static void blpopBlockTimeout(String[] args) {
        String host = args[1];
        int port = Integer.parseInt(args[2]);
        int blockMs = Integer.parseInt(args[3]);
        long start = System.nanoTime();
        try (JedisPool pool = pool(host, port, 2, 1000, 500, 2000, blockMs);
             Jedis jedis = pool.getResource()) {
            try {
                jedis.blpop(0, "lab:no-such-list");
                print("blpop-block-timeout", "unexpected-success", start, "reply=ok");
                System.exit(1);
            } catch (Exception e) {
                printFail("blpop-block-timeout", start, e);
            }
        }
    }

    private static void blpopSoOnly(String[] args) {
        String host = args[1];
        int port = Integer.parseInt(args[2]);
        int soMs = Integer.parseInt(args[3]);
        long start = System.nanoTime();
        try (JedisPool pool = pool(host, port, 2, 1000, 500, soMs, 0);
             Jedis jedis = pool.getResource()) {
            try {
                jedis.blpop(0, "lab:no-such-list");
                print("blpop-so-only", "unexpected-success", start, "reply=ok");
                System.exit(1);
            } catch (Exception e) {
                printFail("blpop-so-only", start, e);
            }
        }
    }

    private static JedisPool pool(String host, int port, int maxTotal, long maxWaitMs,
                                  int connectMs, int soMs, int blockingMs) {
        JedisPoolConfig poolConfig = new JedisPoolConfig();
        poolConfig.setMaxTotal(maxTotal);
        poolConfig.setMaxIdle(maxTotal);
        poolConfig.setMinIdle(0);
        poolConfig.setMaxWait(Duration.ofMillis(maxWaitMs));
        poolConfig.setBlockWhenExhausted(true);
        DefaultJedisClientConfig clientConfig = DefaultJedisClientConfig.builder()
                .connectionTimeoutMillis(connectMs)
                .socketTimeoutMillis(soMs)
                .blockingSocketTimeoutMillis(blockingMs)
                .build();
        return new JedisPool(poolConfig, new HostAndPort(host, port), clientConfig);
    }

    private static void print(String mode, String result, long start, String extra) {
        System.out.println("mode=" + mode + " result=" + result
                + " elapsedMs=" + elapsedMs(start) + " " + extra);
    }

    private static void printFail(String mode, long start, Exception e) {
        StringBuilder sb = new StringBuilder();
        sb.append("mode=").append(mode)
                .append(" result=timeout elapsedMs=").append(elapsedMs(start))
                .append(" type=").append(e.getClass().getName())
                .append(" msg=").append(e.getMessage());
        Throwable cause = e.getCause();
        while (cause != null) {
            sb.append(" cause=").append(cause.getClass().getName())
                    .append(":").append(cause.getMessage());
            cause = cause.getCause();
        }
        System.out.println(sb);
    }

    private static long elapsedMs(long start) {
        return (System.nanoTime() - start) / 1_000_000L;
    }
}
