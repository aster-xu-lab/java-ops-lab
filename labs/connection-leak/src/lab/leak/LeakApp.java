package lab.leak;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;

import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.Executors;

/**
 * 连接泄漏演示服务。
 * /api/ok   借出后归还
 * /api/leak 借出后故意不归还，请求线程结束，连接仍占在池外
 * /api/pool 查看 active/idle/waiting 和借出栈
 * /api/reset 把泄漏连接强制归还，便于对照恢复
 */
public final class LeakApp {

    private static final int POOL_SIZE = 3;
    private static final long BORROW_TIMEOUT_MS = 1500L;

    private final SimpleConnectionPool pool = new SimpleConnectionPool(POOL_SIZE, BORROW_TIMEOUT_MS);
    private final List<SimpleConnectionPool.PooledConnection> leaked = new CopyOnWriteArrayList<>();

    public static void main(String[] args) throws Exception {
        int port = args.length > 0 ? Integer.parseInt(args[0]) : 19180;
        new LeakApp().start(port);
    }

    private void start(int port) throws IOException {
        HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", port), 0);
        server.createContext("/health", this::health);
        server.createContext("/api/ok", this::ok);
        server.createContext("/api/leak", this::leak);
        server.createContext("/api/pool", this::poolStats);
        server.createContext("/api/reset", this::reset);
        server.setExecutor(Executors.newFixedThreadPool(16, r -> {
            Thread t = new Thread(r);
            t.setName("leak-http-" + t.threadId());
            return t;
        }));
        server.start();
        System.out.println("LeakApp listening on " + port + " poolSize=" + POOL_SIZE);
    }

    private void health(HttpExchange ex) throws IOException {
        write(ex, 200, "{\"status\":\"UP\"}");
    }

    private void ok(HttpExchange ex) throws IOException {
        SimpleConnectionPool.PooledConnection conn = null;
        try {
            conn = pool.borrow();
            String result = conn.query();
            write(ex, 200, "{\"path\":\"ok\",\"result\":\"" + result + "\"}");
        } catch (SimpleConnectionPool.BorrowTimeoutException e) {
            write(ex, 503, "{\"path\":\"ok\",\"error\":\"" + escape(e.getMessage()) + "\"}");
        } finally {
            if (conn != null) {
                conn.close();
            }
        }
    }

    private void leak(HttpExchange ex) throws IOException {
        try {
            SimpleConnectionPool.PooledConnection conn = pool.borrow();
            conn.query();
            // 故意不 close。放进列表是为了防止被误认为“请求结束就会自动归还”。
            leaked.add(conn);
            write(ex, 200, "{\"path\":\"leak\",\"connId\":" + conn.id()
                    + ",\"leaked\":" + leaked.size() + "}");
        } catch (SimpleConnectionPool.BorrowTimeoutException e) {
            write(ex, 503, "{\"path\":\"leak\",\"error\":\"" + escape(e.getMessage()) + "\"}");
        }
    }

    private void poolStats(HttpExchange ex) throws IOException {
        Map<String, Object> stats = pool.stats();
        StringBuilder sb = new StringBuilder();
        sb.append('{');
        sb.append("\"maxSize\":").append(stats.get("maxSize")).append(',');
        sb.append("\"active\":").append(stats.get("active")).append(',');
        sb.append("\"idle\":").append(stats.get("idle")).append(',');
        sb.append("\"waiting\":").append(stats.get("waiting")).append(',');
        sb.append("\"borrowTimeoutMs\":").append(stats.get("borrowTimeoutMs")).append(',');
        sb.append("\"leakedHeld\":").append(leaked.size()).append(',');
        sb.append("\"holders\":[");
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> holders = (List<Map<String, Object>>) stats.get("holders");
        for (int i = 0; i < holders.size(); i++) {
            Map<String, Object> row = holders.get(i);
            if (i > 0) {
                sb.append(',');
            }
            sb.append("{\"id\":").append(row.get("id"))
                    .append(",\"borrowerThread\":\"").append(escape(String.valueOf(row.get("borrowerThread"))))
                    .append("\",\"borrowStack\":\"").append(escape(String.valueOf(row.get("borrowStack"))))
                    .append("\"}");
        }
        sb.append("]}");
        write(ex, 200, sb.toString());
    }

    private void reset(HttpExchange ex) throws IOException {
        List<SimpleConnectionPool.PooledConnection> copy = new ArrayList<>(leaked);
        leaked.clear();
        for (SimpleConnectionPool.PooledConnection conn : copy) {
            conn.close();
        }
        write(ex, 200, "{\"reset\":true,\"returned\":" + copy.size() + "}");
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
}
