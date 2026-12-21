package lab.release;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;

import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.Executors;

/**
 * 最小发布单元：对外报告 version / instance。
 * 版本在构建时写入 BuildInfo，运行中的进程不会自己变成另一个版本。
 */
public final class ReleaseApp {

    private ReleaseApp() {
    }

    public static void main(String[] args) throws Exception {
        int port = args.length > 0 ? Integer.parseInt(args[0]) : 19280;
        String instance = args.length > 1 ? args[1] : "solo";
        HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", port), 0);
        server.createContext("/health", ex -> write(ex, 200, "{\"status\":\"UP\"}"));
        server.createContext("/api/version", ex -> {
            String body = "{\"version\":\"" + BuildInfo.VERSION
                    + "\",\"instance\":\"" + instance
                    + "\",\"port\":" + port + "}";
            write(ex, 200, body);
        });
        server.setExecutor(Executors.newCachedThreadPool());
        server.start();
        System.out.println("ReleaseApp version=" + BuildInfo.VERSION
                + " instance=" + instance + " port=" + port);
    }

    private static void write(HttpExchange ex, int code, String body) throws IOException {
        byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        ex.getResponseHeaders().set("Content-Type", "application/json; charset=utf-8");
        ex.sendResponseHeaders(code, bytes.length);
        try (OutputStream os = ex.getResponseBody()) {
            os.write(bytes);
        }
    }
}
