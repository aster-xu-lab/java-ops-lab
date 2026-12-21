package lab.redis;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

/**
 * 教学用最小 RESP 客户端。只覆盖本实验需要的命令，用来把连接超时、读超时和阻塞读暴露在栈上。
 * 不是 Jedis / Lettuce 的替代实现。
 */
public final class RespClient implements AutoCloseable {

    private final Socket socket;
    private final InputStream in;
    private final OutputStream out;
    private final int soTimeoutMs;

    public RespClient(String host, int port, int connectTimeoutMs, int soTimeoutMs) throws IOException {
        this.soTimeoutMs = soTimeoutMs;
        this.socket = new Socket();
        this.socket.connect(new InetSocketAddress(host, port), connectTimeoutMs);
        this.socket.setSoTimeout(soTimeoutMs);
        this.socket.setTcpNoDelay(true);
        this.in = new BufferedInputStream(socket.getInputStream());
        this.out = socket.getOutputStream();
    }

    public int soTimeoutMs() {
        return soTimeoutMs;
    }

    public Object call(String... args) throws IOException {
        writeCommand(args);
        return readReply();
    }

    public String callText(String... args) throws IOException {
        Object reply = call(args);
        return stringify(reply);
    }

    private void writeCommand(String[] args) throws IOException {
        StringBuilder sb = new StringBuilder();
        sb.append('*').append(args.length).append("\r\n");
        for (String arg : args) {
            byte[] bytes = arg.getBytes(StandardCharsets.UTF_8);
            sb.append('$').append(bytes.length).append("\r\n");
            sb.append(arg).append("\r\n");
        }
        out.write(sb.toString().getBytes(StandardCharsets.UTF_8));
        out.flush();
    }

    private Object readReply() throws IOException {
        int prefix = in.read();
        if (prefix < 0) {
            throw new IOException("Redis 连接已关闭");
        }
        switch (prefix) {
            case '+':
                return readLine();
            case '-':
                throw new IOException("Redis error: " + readLine());
            case ':':
                return Long.parseLong(readLine());
            case '$':
                return readBulk();
            case '*':
                return readArray();
            default:
                throw new IOException("无法识别的 RESP 前缀: " + (char) prefix);
        }
    }

    private String readBulk() throws IOException {
        int len = Integer.parseInt(readLine());
        if (len < 0) {
            return null;
        }
        byte[] buf = in.readNBytes(len);
        if (buf.length != len) {
            throw new IOException("bulk 长度不足");
        }
        expectCrlf();
        return new String(buf, StandardCharsets.UTF_8);
    }

    private List<Object> readArray() throws IOException {
        int len = Integer.parseInt(readLine());
        if (len < 0) {
            return null;
        }
        List<Object> items = new ArrayList<>(len);
        for (int i = 0; i < len; i++) {
            items.add(readReply());
        }
        return items;
    }

    private String readLine() throws IOException {
        ByteArrayOutputStream buf = new ByteArrayOutputStream();
        while (true) {
            int b = in.read();
            if (b < 0) {
                throw new IOException("读取 RESP 行时连接关闭");
            }
            if (b == '\r') {
                int n = in.read();
                if (n != '\n') {
                    throw new IOException("RESP 行结束符不是 CRLF");
                }
                return buf.toString(StandardCharsets.UTF_8);
            }
            buf.write(b);
        }
    }

    private void expectCrlf() throws IOException {
        int cr = in.read();
        int lf = in.read();
        if (cr != '\r' || lf != '\n') {
            throw new IOException("bulk 后缺少 CRLF");
        }
    }

    static String stringify(Object reply) {
        if (reply == null) {
            return "null";
        }
        if (reply instanceof List<?> list) {
            StringBuilder sb = new StringBuilder();
            for (int i = 0; i < list.size(); i++) {
                if (i > 0) {
                    sb.append('|');
                }
                sb.append(stringify(list.get(i)));
            }
            return sb.toString();
        }
        return String.valueOf(reply);
    }

    @Override
    public void close() {
        try {
            socket.close();
        } catch (IOException ignored) {
            // 关闭失败不影响实验结论
        }
    }
}
