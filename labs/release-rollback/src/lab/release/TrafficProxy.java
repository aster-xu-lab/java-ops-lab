package lab.release;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

/**
 * 本机流量入口。
 * 单后端：模拟蓝绿切流，rollback 就是把入口指回旧颜色。
 * 多后端：模拟滚动期间新旧并存，按顺序轮询。
 *
 * 参数：listenPort backendUrl [backendUrl...]
 */
public final class TrafficProxy {

    private static final HttpClient CLIENT = HttpClient.newBuilder()
            .connectTimeout(Duration.ofSeconds(2))
            .build();

    private final AtomicReference<List<String>> backends;
    private final AtomicInteger cursor = new AtomicInteger();

    private TrafficProxy(List<String> initial) {
        this.backends = new AtomicReference<>(List.copyOf(initial));
    }

    public static void main(String[] args) throws Exception {
        if (args.length < 2) {
            throw new IllegalArgumentException("usage: TrafficProxy listenPort backendUrl [backendUrl...]");
        }
        int port = Integer.parseInt(args[0]);
        List<String> initial = new ArrayList<>();
        for (int i = 1; i < args.length; i++) {
            initial.add(trimSlash(args[i]));
        }
        new TrafficProxy(initial).start(port);
    }

    private void start(int port) throws IOException {
        HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", port), 0);
        server.createContext("/health", ex -> write(ex, 200, "{\"status\":\"UP\"}"));
        server.createContext("/admin/backends", this::adminBackends);
        server.createContext("/api/version", this::forwardVersion);
        server.setExecutor(Executors.newCachedThreadPool());
        server.start();
        System.out.println("TrafficProxy port=" + port + " backends=" + backends.get());
    }

    private void adminBackends(HttpExchange ex) throws IOException {
        if ("POST".equalsIgnoreCase(ex.getRequestMethod())) {
            String query = ex.getRequestURI().getQuery();
            List<String> next = parseUrls(query);
            if (next.isEmpty()) {
                write(ex, 400, "{\"error\":\"missing url\"}");
                return;
            }
            backends.set(List.copyOf(next));
            cursor.set(0);
        }
        write(ex, 200, "{\"backends\":" + toJsonArray(backends.get()) + "}");
    }

    private void forwardVersion(HttpExchange ex) throws IOException {
        List<String> current = backends.get();
        if (current.isEmpty()) {
            write(ex, 503, "{\"error\":\"no backend\"}");
            return;
        }
        int idx = Math.floorMod(cursor.getAndIncrement(), current.size());
        String target = current.get(idx) + "/api/version";
        try {
            HttpRequest req = HttpRequest.newBuilder(URI.create(target))
                    .timeout(Duration.ofSeconds(2))
                    .GET()
                    .build();
            HttpResponse<String> resp = CLIENT.send(req, HttpResponse.BodyHandlers.ofString());
            write(ex, resp.statusCode(), resp.body());
        } catch (Exception e) {
            write(ex, 502, "{\"error\":\"backend failed\",\"target\":\"" + target + "\"}");
        }
    }

    private static List<String> parseUrls(String query) {
        List<String> urls = new ArrayList<>();
        if (query == null || query.isBlank()) {
            return urls;
        }
        for (String part : query.split("&")) {
            int eq = part.indexOf('=');
            if (eq > 0 && "url".equals(part.substring(0, eq))) {
                urls.add(trimSlash(part.substring(eq + 1)));
            }
        }
        return urls;
    }

    private static String trimSlash(String url) {
        if (url.endsWith("/")) {
            return url.substring(0, url.length() - 1);
        }
        return url;
    }

    private static String toJsonArray(List<String> values) {
        StringBuilder sb = new StringBuilder("[");
        for (int i = 0; i < values.size(); i++) {
            if (i > 0) {
                sb.append(',');
            }
            sb.append('"').append(values.get(i)).append('"');
        }
        sb.append(']');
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

    @SuppressWarnings("unused")
    private static String readBody(HttpExchange ex) throws IOException {
        try (InputStream in = ex.getRequestBody()) {
            return new String(in.readAllBytes(), StandardCharsets.UTF_8);
        }
    }
}
