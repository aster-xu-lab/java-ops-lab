package com.javaops.lab.inventory;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;

import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicLong;

/**
 * 可热改延迟的库存模拟。DELAY_MS=0 表示健康；调大后拖住调用方工作线程。
 */
public final class InventoryMockServer {

    private static final AtomicLong delayMs = new AtomicLong(0);

    public static void main(String[] args) throws IOException {
        int port = intEnv("PORT", 18081);
        delayMs.set(longEnv("DELAY_MS", 0L));

        HttpServer server = HttpServer.create(new InetSocketAddress(port), 0);
        server.setExecutor(Executors.newCachedThreadPool(r -> {
            Thread t = new Thread(r, "inventory-worker");
            t.setDaemon(true);
            return t;
        }));

        server.createContext("/health", exchange -> writeJson(exchange, 200,
                "{\"status\":\"UP\",\"delayMs\":" + delayMs.get() + "}"));

        server.createContext("/admin/delay", exchange -> {
            String raw = queryParam(exchange, "ms", null);
            if (raw == null) {
                writeJson(exchange, 400, "{\"error\":\"missing ms\"}");
                return;
            }
            delayMs.set(Long.parseLong(raw));
            writeJson(exchange, 200, "{\"delayMs\":" + delayMs.get() + "}");
        });

        server.createContext("/api/inventory/stock", exchange -> {
            if (!"GET".equalsIgnoreCase(exchange.getRequestMethod())) {
                writeJson(exchange, 405, "{\"error\":\"method not allowed\"}");
                return;
            }
            long sleep = delayMs.get();
            if (sleep > 0) {
                try {
                    Thread.sleep(sleep);
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                    writeJson(exchange, 503, "{\"error\":\"interrupted\"}");
                    return;
                }
            }
            String sku = queryParam(exchange, "sku", "UNKNOWN");
            writeJson(exchange, 200,
                    "{\"sku\":\"" + sku + "\",\"available\":42,\"delayMs\":" + sleep + "}");
        });

        server.start();
        System.out.printf("inventory-mock listening on :%d delayMs=%d%n", port, delayMs.get());
    }

    private static String queryParam(HttpExchange exchange, String key, String defaultValue) {
        String query = exchange.getRequestURI().getQuery();
        if (query == null || query.isBlank()) {
            return defaultValue;
        }
        for (String part : query.split("&")) {
            String[] kv = part.split("=", 2);
            if (kv.length == 2 && key.equals(kv[0])) {
                return kv[1];
            }
        }
        return defaultValue;
    }

    private static void writeJson(HttpExchange exchange, int status, String body) throws IOException {
        byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        exchange.getResponseHeaders().set("Content-Type", "application/json; charset=utf-8");
        exchange.sendResponseHeaders(status, bytes.length);
        try (OutputStream os = exchange.getResponseBody()) {
            os.write(bytes);
        }
    }

    private static int intEnv(String name, int defaultValue) {
        String value = System.getenv(name);
        if (value == null || value.isBlank()) {
            return defaultValue;
        }
        return Integer.parseInt(value.trim());
    }

    private static long longEnv(String name, long defaultValue) {
        String value = System.getenv(name);
        if (value == null || value.isBlank()) {
            return defaultValue;
        }
        return Long.parseLong(value.trim());
    }
}
