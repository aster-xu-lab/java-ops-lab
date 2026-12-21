package com.javaops.lab.troubleshoot;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import javax.sql.DataSource;
import java.sql.Connection;
import java.sql.ResultSet;
import java.sql.Statement;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.Future;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;

@RestController
public class PoolAndDbController {

    private static final Logger log = LoggerFactory.getLogger(PoolAndDbController.class);

    private final ThreadPoolExecutor bizPool;
    private final DataSource dataSource;
    private final JdbcTemplate jdbc;
    private final LabProperties props;

    public PoolAndDbController(
            ThreadPoolExecutor bizPool, DataSource dataSource, JdbcTemplate jdbc, LabProperties props) {
        this.bizPool = bizPool;
        this.dataSource = dataSource;
        this.jdbc = jdbc;
        this.props = props;
    }

    /**
     * 业务线程池：core=max=2，队列 4，AbortPolicy。
     * Tomcat 线程在 Future.get 上等待，池满后抛 RejectedExecutionException。
     */
    @GetMapping("/api/pool/biz")
    public Map<String, Object> biz(@RequestParam(defaultValue = "1500") long workMs) throws Exception {
        long started = System.currentTimeMillis();
        Future<Long> future;
        try {
            future = bizPool.submit(() -> {
                Thread.sleep(Math.max(workMs, 1));
                return workMs;
            });
        } catch (RejectedExecutionException ex) {
            log.warn("biz pool rejected active={} queue={}", bizPool.getActiveCount(), bizPool.getQueue().size());
            throw ex;
        }
        future.get(30, TimeUnit.SECONDS);
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("scenario", "biz-thread-pool");
        body.put("active", bizPool.getActiveCount());
        body.put("queue", bizPool.getQueue().size());
        body.put("elapsedMs", System.currentTimeMillis() - started);
        return body;
    }

    @GetMapping("/api/pool/stats")
    public Map<String, Object> poolStats() {
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("instanceId", props.getInstanceId());
        body.put("bizActive", bizPool.getActiveCount());
        body.put("bizPoolSize", bizPool.getPoolSize());
        body.put("bizQueue", bizPool.getQueue().size());
        body.put("bizCompleted", bizPool.getCompletedTaskCount());
        return body;
    }

    /** 借出连接后执行慢 SQL（H2 SLEEP_MS），把连接池占满。 */
    @GetMapping("/api/db/hold")
    public Map<String, Object> hold(@RequestParam(defaultValue = "2500") int ms) throws Exception {
        long started = System.currentTimeMillis();
        try (Connection conn = dataSource.getConnection();
             Statement st = conn.createStatement();
             ResultSet rs = st.executeQuery("SELECT SLEEP_MS(" + Math.max(ms, 1) + ")")) {
            rs.next();
        }
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("scenario", "connection-pool");
        body.put("holdMs", ms);
        body.put("elapsedMs", System.currentTimeMillis() - started);
        return body;
    }

    /** 可控慢查询：SQL 本身 sleep，模拟执行时间长的语句。 */
    @GetMapping("/api/db/slow")
    public Map<String, Object> slow(@RequestParam(defaultValue = "800") int ms) {
        long started = System.currentTimeMillis();
        Integer slept = jdbc.queryForObject("SELECT SLEEP_MS(?)", Integer.class, Math.max(ms, 1));
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("scenario", "slow-sql");
        body.put("sleptMs", slept);
        body.put("elapsedMs", System.currentTimeMillis() - started);
        log.info("slow sql sleptMs={} elapsedMs={}", slept, body.get("elapsedMs"));
        return body;
    }

    /** 走主键/唯一索引。 */
    @GetMapping("/api/db/by-order-no")
    public Map<String, Object> byOrderNo(@RequestParam(defaultValue = "ORD-1") String orderNo) {
        long started = System.currentTimeMillis();
        Integer id = jdbc.queryForObject("SELECT id FROM orders WHERE order_no = ?", Integer.class, orderNo);
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("scenario", "indexed-sql");
        body.put("id", id);
        body.put("elapsedMs", System.currentTimeMillis() - started);
        return body;
    }

    /** 无索引 LIKE 全表扫描，和 by-order-no 对照。 */
    @GetMapping("/api/db/scan")
    public Map<String, Object> scan(@RequestParam(defaultValue = "NEEDLE-ITEM") String note) {
        long started = System.currentTimeMillis();
        Integer hits = jdbc.queryForObject(
                "SELECT COUNT(*) FROM order_item_scan WHERE note LIKE ?",
                Integer.class, "%" + note + "%");
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("scenario", "full-scan");
        body.put("hits", hits);
        body.put("elapsedMs", System.currentTimeMillis() - started);
        log.info("full scan note={} hits={} elapsedMs={}", note, hits, body.get("elapsedMs"));
        return body;
    }

    @GetMapping("/api/scope/fast")
    public Map<String, Object> fast() {
        return Map.of("scenario", "scope-fast", "instanceId", props.getInstanceId());
    }

    @GetMapping("/api/scope/slow")
    public Map<String, Object> scopeSlow() throws InterruptedException {
        Thread.sleep(600);
        return Map.of("scenario", "scope-slow", "instanceId", props.getInstanceId(), "delayMs", 600);
    }
}
