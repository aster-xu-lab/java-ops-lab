package com.javaops.lab.troubleshoot;

import org.springframework.stereotype.Component;

import java.util.ArrayList;
import java.util.List;

/**
 * 故意用静态可达集合持有堆内存，模拟缓存/ThreadLocal 泄漏。
 */
@Component
public class LeakStore {

    private static final List<byte[]> HELD = new ArrayList<>();

    public synchronized void hold(int megabytes) {
        int mb = Math.max(megabytes, 1);
        byte[] chunk = new byte[mb * 1024 * 1024];
        chunk[0] = 1;
        chunk[chunk.length - 1] = 2;
        HELD.add(chunk);
    }

    public synchronized int chunkCount() {
        return HELD.size();
    }

    public synchronized long heldBytes() {
        long total = 0;
        for (byte[] chunk : HELD) {
            total += chunk.length;
        }
        return total;
    }

    public synchronized void clear() {
        HELD.clear();
    }
}
