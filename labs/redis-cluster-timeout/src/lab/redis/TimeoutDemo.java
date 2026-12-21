package lab.redis;

import java.net.SocketTimeoutException;

/**
 * 对照连接超时和读超时。
 *
 * 用法：
 *   TimeoutDemo ping &lt;host&gt; &lt;port&gt; &lt;connectMs&gt; &lt;soMs&gt;
 *   TimeoutDemo connect-timeout &lt;host&gt; &lt;port&gt; &lt;connectMs&gt;
 *   TimeoutDemo read-timeout &lt;host&gt; &lt;port&gt; &lt;connectMs&gt; &lt;soMs&gt; &lt;blpopSeconds&gt;
 */
public final class TimeoutDemo {

    public static void main(String[] args) throws Exception {
        if (args.length < 1) {
            System.err.println("需要子命令: ping | connect-timeout | read-timeout");
            System.exit(2);
        }
        String mode = args[0];
        switch (mode) {
            case "ping" -> ping(args);
            case "connect-timeout" -> connectTimeout(args);
            case "read-timeout" -> readTimeout(args);
            default -> {
                System.err.println("未知子命令: " + mode);
                System.exit(2);
            }
        }
    }

    private static void ping(String[] args) {
        String host = args[1];
        int port = Integer.parseInt(args[2]);
        int connectMs = Integer.parseInt(args[3]);
        int soMs = Integer.parseInt(args[4]);
        long start = System.nanoTime();
        try (RespClient client = new RespClient(host, port, connectMs, soMs)) {
            String reply = client.callText("PING");
            print(modeLine("ping", "ok", start, "reply=" + reply
                    + " connectTimeoutMs=" + connectMs + " soTimeoutMs=" + soMs));
        } catch (Exception e) {
            print(modeLine("ping", "error", start, describe(e)));
            System.exit(1);
        }
    }

    private static void connectTimeout(String[] args) {
        String host = args[1];
        int port = Integer.parseInt(args[2]);
        int connectMs = Integer.parseInt(args[3]);
        long start = System.nanoTime();
        try (RespClient client = new RespClient(host, port, connectMs, 1000)) {
            String reply = client.callText("PING");
            print(modeLine("connect-timeout", "unexpected-ok", start, "reply=" + reply));
            System.exit(1);
        } catch (Exception e) {
            boolean timeout = isTimeout(e);
            print(modeLine("connect-timeout", timeout ? "timeout" : "error", start,
                    "connectTimeoutMs=" + connectMs + " " + describe(e)));
            if (!timeout) {
                System.exit(1);
            }
        }
    }

    private static void readTimeout(String[] args) {
        String host = args[1];
        int port = Integer.parseInt(args[2]);
        int connectMs = Integer.parseInt(args[3]);
        int soMs = Integer.parseInt(args[4]);
        int blpopSeconds = Integer.parseInt(args[5]);
        long start = System.nanoTime();
        try (RespClient client = new RespClient(host, port, connectMs, soMs)) {
            String reply = client.callText("BLPOP", "lab:timeout-empty", String.valueOf(blpopSeconds));
            print(modeLine("read-timeout", "unexpected-ok", start, "reply=" + reply));
            System.exit(1);
        } catch (Exception e) {
            boolean timeout = isTimeout(e);
            print(modeLine("read-timeout", timeout ? "timeout" : "error", start,
                    "soTimeoutMs=" + soMs + " blpopSeconds=" + blpopSeconds + " " + describe(e)));
            if (!timeout) {
                System.exit(1);
            }
        }
    }

    private static boolean isTimeout(Throwable e) {
        while (e != null) {
            if (e instanceof SocketTimeoutException) {
                return true;
            }
            String msg = e.getMessage();
            if (msg != null && msg.toLowerCase().contains("timed out")) {
                return true;
            }
            e = e.getCause();
        }
        return false;
    }

    private static String describe(Throwable e) {
        return "errorClass=" + e.getClass().getName() + " error=" + String.valueOf(e.getMessage());
    }

    private static String modeLine(String mode, String result, long startNs, String extra) {
        long elapsedMs = (System.nanoTime() - startNs) / 1_000_000L;
        return "mode=" + mode + " result=" + result + " elapsedMs=" + elapsedMs + " " + extra;
    }

    private static void print(String line) {
        System.out.println(line);
    }
}
