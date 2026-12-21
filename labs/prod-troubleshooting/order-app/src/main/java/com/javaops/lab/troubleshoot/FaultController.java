package com.javaops.lab.troubleshoot;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.LinkedHashMap;
import java.util.Map;

@RestController
@RequestMapping("/api/fault")
public class FaultController {

    private static final Logger log = LoggerFactory.getLogger(FaultController.class);

    private final Object hotLock = new Object();
    private final Object lockA = new Object();
    private final Object lockB = new Object();
    private final LeakStore leakStore;
    private final LabProperties props;

    public FaultController(LeakStore leakStore, LabProperties props) {
        this.leakStore = leakStore;
        this.props = props;
    }

    /** CPU 热点：请求线程做运算，不 sleep。 */
    @GetMapping("/cpu")
    public Map<String, Object> cpu(@RequestParam(defaultValue = "3000") long ms) {
        long end = System.nanoTime() + Math.max(ms, 1) * 1_000_000L;
        double acc = 0;
        while (System.nanoTime() < end) {
            acc += Math.sqrt(acc + 1.0001);
        }
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("scenario", "cpu");
        body.put("instanceId", props.getInstanceId());
        body.put("burnMs", ms);
        body.put("acc", acc);
        return body;
    }

    /** 堆泄漏：把字节数组挂到静态集合，Young GC 回收不掉。 */
    @GetMapping("/leak")
    public Map<String, Object> leak(@RequestParam(defaultValue = "8") int mb) {
        leakStore.hold(mb);
        log.warn("leak hold mb={} chunks={} heldBytes={}", mb, leakStore.chunkCount(), leakStore.heldBytes());
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("scenario", "leak");
        body.put("heldBytes", leakStore.heldBytes());
        body.put("chunks", leakStore.chunkCount());
        return body;
    }

    @PostMapping("/leak/clear")
    public Map<String, Object> clearLeak() {
        leakStore.clear();
        return Map.of("cleared", true);
    }

    /** 锁竞争：所有请求抢同一把监视器，临界区里 sleep。 */
    @GetMapping("/lock")
    public Map<String, Object> lock(@RequestParam(defaultValue = "200") long holdMs) throws InterruptedException {
        long started = System.currentTimeMillis();
        synchronized (hotLock) {
            Thread.sleep(Math.max(holdMs, 1));
        }
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("scenario", "lock-contention");
        body.put("waitedMs", System.currentTimeMillis() - started);
        return body;
    }

    /**
     * 死锁：dir=ab 先 A 后 B；dir=ba 先 B 后 A。并发打两种顺序即可互相卡住。
     */
    @GetMapping("/deadlock")
    public Map<String, Object> deadlock(@RequestParam(defaultValue = "ab") String dir) throws InterruptedException {
        if ("ba".equalsIgnoreCase(dir)) {
            synchronized (lockB) {
                Thread.sleep(80);
                synchronized (lockA) {
                    return Map.of("scenario", "deadlock", "dir", "ba", "ok", true);
                }
            }
        }
        synchronized (lockA) {
            Thread.sleep(80);
            synchronized (lockB) {
                return Map.of("scenario", "deadlock", "dir", "ab", "ok", true);
            }
        }
    }

    /** 制造短命大对象，抬高分配速率，观察 GC 暂停对旁路接口的影响。 */
    @GetMapping("/gc")
    public Map<String, Object> gc(
            @RequestParam(defaultValue = "4") int mb,
            @RequestParam(defaultValue = "30") int times) {
        int size = Math.max(mb, 1) * 1024 * 1024;
        int rounds = Math.max(times, 1);
        long checksum = 0;
        for (int i = 0; i < rounds; i++) {
            byte[] garbage = new byte[size];
            garbage[0] = (byte) i;
            garbage[garbage.length - 1] = 1;
            checksum += garbage[0] + garbage[garbage.length - 1];
        }
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("scenario", "gc-churn");
        body.put("allocatedBytes", (long) size * rounds);
        body.put("checksum", checksum);
        return body;
    }
}
