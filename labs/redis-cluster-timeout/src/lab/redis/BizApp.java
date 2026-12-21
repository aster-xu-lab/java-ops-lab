package lab.redis;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;

import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.SocketTimeoutException;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Semaphore;
import java.util.concurrent.ThreadFactory;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * 用很小的业务线程池演示：Redis 阻塞命令会占住工作线程。
 * soTimeoutMs=0 表示读超时无限等待，BLPOP 期间线程一直停在 socket 读。
 */
public final class BizApp {

    private final String redisHost;
    private final int redisPort;
    private final int connectTimeoutMs;
    private final int soTimeoutMs;
    private final int workers;
    private final AtomicInteger inFlight = new AtomicInteger();
    private final AtomicInteger seq = new AtomicInteger();
    private final Semaphore bizSlots;

    public static void main(String[] args) throws Exception {
        int port = arg(args, 0, 18110);
        String redisHost = argStr(args, 1, "127.0.0.1");
        int redisPort = arg(args, 2, 7110);
        int workers = arg(args, 3, 2);
        int connectTimeoutMs = arg(args, 4, 500);
        int soTimeoutMs = arg(args, 5, 0);
        new BizApp(redisHost, redisPort, connectTimeoutMs, soTimeoutMs, workers).start(port);
    }

    private BizApp(String redisHost, int redisPort, int connectTimeoutMs, int soTimeoutMs, int workers) {
        this.redisHost = redisHost;
        this.redisPort = redisPort;
        this.connectTimeoutMs = connectTimeoutMs;
        this.soTimeoutMs = soTimeoutMs;
        this.workers = workers;
        this.bizSlots = new Semaphore(workers);
    }

    private void start(int port) throws IOException {
        HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", port), 0);
        server.createContext("/health", this::health);
        server.createContext("/api/status", this::status);
        server.createContext("/api/ping", this::ping);
        server.createContext("/api/block", this::block);
        server.createContext("/api/push", this::push);
        ThreadFactory factory = r -> {
            Thread t = new Thread(r);
            t.setName("redis-biz-" + seq.incrementAndGet());
            return t;
        };
        // HTTP 线程多于业务名额，这样 /health 与 /api/status 在 BLPOP 占满时仍能返回。
        ExecutorService pool = Executors.newFixedThreadPool(Math.max(workers + 4, 6), factory);
        server.setExecutor(pool);
        server.start();
        System.out.println("BizApp listening on " + port
                + " redis=" + redisHost + ":" + redisPort
                + " workers=" + workers
                + " connectTimeoutMs=" + connectTimeoutMs
                + " soTimeoutMs=" + soTimeoutMs);
    }

    private void health(HttpExchange ex) throws IOException {
        write(ex, 200, "{\"status\":\"UP\"}");
    }

    private void status(HttpExchange ex) throws IOException {
        write(ex, 200, "{"
                + "\"workers\":" + workers + ","
                + "\"inFlight\":" + inFlight.get() + ","
                + "\"availableSlots\":" + bizSlots.availablePermits() + ","
                + "\"connectTimeoutMs\":" + connectTimeoutMs + ","
                + "\"soTimeoutMs\":" + soTimeoutMs + ","
                + "\"thread\":\"" + escape(Thread.currentThread().getName()) + "\""
                + "}");
    }

    private void ping(HttpExchange ex) throws IOException {
        if (!bizSlots.tryAcquire()) {
            write(ex, 503, "{\"path\":\"ping\",\"error\":\"biz threads busy\",\"inFlight\":" + inFlight.get() + "}");
            return;
        }
        inFlight.incrementAndGet();
        long start = System.nanoTime();
        try (RespClient client = newClient()) {
            String reply = client.callText("PING");
            write(ex, 200, json(Map.of(
                    "path", "ping",
                    "reply", reply,
                    "elapsedMs", elapsed(start),
                    "thread", Thread.currentThread().getName()
            )));
        } catch (Exception e) {
            writeError(ex, "ping", start, e);
        } finally {
            inFlight.decrementAndGet();
            bizSlots.release();
        }
    }

    private void block(HttpExchange ex) throws IOException {
        Map<String, String> q = query(ex);
        String key = q.getOrDefault("key", "lab:jobs");
        String timeout = q.getOrDefault("timeout", "0");
        try {
            bizSlots.acquire();
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            write(ex, 500, "{\"path\":\"block\",\"error\":\"interrupted\"}");
            return;
        }
        inFlight.incrementAndGet();
        long start = System.nanoTime();
        System.out.println("block start thread=" + Thread.currentThread().getName()
                + " key=" + key + " timeout=" + timeout + " soTimeoutMs=" + soTimeoutMs);
        try (RespClient client = newClient()) {
            String reply = client.callText("BLPOP", key, timeout);
            System.out.println("block done thread=" + Thread.currentThread().getName()
                    + " elapsedMs=" + elapsed(start) + " reply=" + reply);
            write(ex, 200, json(Map.of(
                    "path", "block",
                    "reply", reply,
                    "elapsedMs", elapsed(start),
                    "thread", Thread.currentThread().getName(),
                    "soTimeoutMs", soTimeoutMs
            )));
        } catch (Exception e) {
            System.out.println("block fail thread=" + Thread.currentThread().getName()
                    + " elapsedMs=" + elapsed(start) + " error=" + e.getMessage());
            writeError(ex, "block", start, e);
        } finally {
            inFlight.decrementAndGet();
            bizSlots.release();
        }
    }

    private void push(HttpExchange ex) throws IOException {
        Map<String, String> q = query(ex);
        String key = q.getOrDefault("key", "lab:jobs");
        String value = q.getOrDefault("value", "job");
        if (!bizSlots.tryAcquire()) {
            write(ex, 503, "{\"path\":\"push\",\"error\":\"biz threads busy\",\"inFlight\":" + inFlight.get() + "}");
            return;
        }
        inFlight.incrementAndGet();
        long start = System.nanoTime();
        try (RespClient client = newClient()) {
            String reply = client.callText("LPUSH", key, value);
            write(ex, 200, json(Map.of(
                    "path", "push",
                    "reply", reply,
                    "elapsedMs", elapsed(start),
                    "thread", Thread.currentThread().getName()
            )));
        } catch (Exception e) {
            writeError(ex, "push", start, e);
        } finally {
            inFlight.decrementAndGet();
            bizSlots.release();
        }
    }

    private RespClient newClient() throws IOException {
        return new RespClient(redisHost, redisPort, connectTimeoutMs, soTimeoutMs);
    }

    private void writeError(HttpExchange ex, String path, long start, Exception e) throws IOException {
        int code = (e instanceof SocketTimeoutException
                || (e.getMessage() != null && e.getMessage().toLowerCase().contains("timed out")))
                ? 504 : 500;
        write(ex, code, json(Map.of(
                "path", path,
                "errorClass", e.getClass().getName(),
                "error", String.valueOf(e.getMessage()),
                "elapsedMs", elapsed(start),
                "thread", Thread.currentThread().getName(),
                "soTimeoutMs", soTimeoutMs
        )));
    }

    private static Map<String, String> query(HttpExchange ex) {
        Map<String, String> map = new LinkedHashMap<>();
        String raw = ex.getRequestURI().getRawQuery();
        if (raw == null || raw.isBlank()) {
            return map;
        }
        for (String part : raw.split("&")) {
            int eq = part.indexOf('=');
            if (eq < 0) {
                map.put(urlDecode(part), "");
            } else {
                map.put(urlDecode(part.substring(0, eq)), urlDecode(part.substring(eq + 1)));
            }
        }
        return map;
    }

    private static String urlDecode(String s) {
        return URLDecoder.decode(s, StandardCharsets.UTF_8);
    }

    private static String json(Map<String, ?> fields) {
        StringBuilder sb = new StringBuilder();
        sb.append('{');
        boolean first = true;
        for (Map.Entry<String, ?> e : fields.entrySet()) {
            if (!first) {
                sb.append(',');
            }
            first = false;
            sb.append('"').append(escape(e.getKey())).append("\":");
            Object v = e.getValue();
            if (v instanceof Number) {
                sb.append(v);
            } else {
                sb.append('"').append(escape(String.valueOf(v))).append('"');
            }
        }
        sb.append('}');
        return sb.toString();
    }

    private static void write(HttpExchange ex, int code, String body) throws IOException {
        byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        ex.getResponseHeaders().set("Content-Type", "application/json; charset=utf-8");
        ex.sendResponseHeaders(code, bytes.length);
        try (OutputStream os = ex.getResponseBody()) {
            os.write(bytes);
        }
    }

    private static String escape(String s) {
        return s.replace("\\", "\\\\").replace("\"", "\\\"");
    }

    private static long elapsed(long startNs) {
        return (System.nanoTime() - startNs) / 1_000_000L;
    }

    private static int arg(String[] args, int idx, int fallback) {
        return args.length > idx ? Integer.parseInt(args[idx]) : fallback;
    }

    private static String argStr(String[] args, int idx, String fallback) {
        return args.length > idx ? args[idx] : fallback;
    }
}
