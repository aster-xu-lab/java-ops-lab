package com.javaops.lab.troubleshoot;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Component;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.List;
import javax.sql.DataSource;

@Component
public class SchemaInitializer implements ApplicationRunner {

    private static final Logger log = LoggerFactory.getLogger(SchemaInitializer.class);

    private final DataSource dataSource;
    private final JdbcTemplate jdbc;
    private final LabProperties props;

    public SchemaInitializer(DataSource dataSource, JdbcTemplate jdbc, LabProperties props) {
        this.dataSource = dataSource;
        this.jdbc = jdbc;
        this.props = props;
    }

    @Override
    public void run(ApplicationArguments args) throws Exception {
        jdbc.execute("CREATE ALIAS IF NOT EXISTS SLEEP_MS FOR \"com.javaops.lab.troubleshoot.H2Sleep.sleepMs\"");
        jdbc.execute("""
                CREATE TABLE IF NOT EXISTS orders (
                  id BIGINT PRIMARY KEY,
                  order_no VARCHAR(32) NOT NULL,
                  buyer_name VARCHAR(64) NOT NULL,
                  remark VARCHAR(128) NOT NULL
                )
                """);
        jdbc.execute("CREATE INDEX IF NOT EXISTS idx_orders_order_no ON orders(order_no)");

        Integer count = jdbc.queryForObject("SELECT COUNT(*) FROM orders", Integer.class);
        if (count != null && count > 0) {
            log.info("orders already seeded rows={}", count);
            return;
        }

        int rows = Math.max(props.getDbSeedRows(), 1000);
        log.info("seeding orders rows={}", rows);
        try (Connection conn = dataSource.getConnection();
             PreparedStatement ps = conn.prepareStatement(
                     "INSERT INTO orders(id, order_no, buyer_name, remark) VALUES (?,?,?,?)")) {
            conn.setAutoCommit(false);
            for (int i = 1; i <= rows; i++) {
                ps.setLong(1, i);
                ps.setString(2, "ORD-" + i);
                ps.setString(3, "buyer-" + (i % 997));
                ps.setString(4, (i % 50 == 0) ? "PROMO-SKU-NEEDLE" : "normal-remark-" + i);
                ps.addBatch();
                if (i % 1000 == 0) {
                    ps.executeBatch();
                    conn.commit();
                }
            }
            ps.executeBatch();
            conn.commit();
        }
        // 再插一张无索引的明细表，专门做全表扫描对照
        jdbc.execute("""
                CREATE TABLE IF NOT EXISTS order_item_scan (
                  id BIGINT PRIMARY KEY,
                  order_id BIGINT NOT NULL,
                  sku VARCHAR(32) NOT NULL,
                  note VARCHAR(128) NOT NULL
                )
                """);
        try (Connection conn = dataSource.getConnection();
             PreparedStatement ps = conn.prepareStatement(
                     "INSERT INTO order_item_scan(id, order_id, sku, note) VALUES (?,?,?,?)")) {
            conn.setAutoCommit(false);
            int items = rows;
            for (int i = 1; i <= items; i++) {
                ps.setLong(1, i);
                ps.setLong(2, i);
                ps.setString(3, "SKU-" + (i % 200));
                ps.setString(4, (i % 80 == 0) ? "NEEDLE-ITEM" : "note-" + i);
                ps.addBatch();
                if (i % 1000 == 0) {
                    ps.executeBatch();
                    conn.commit();
                }
            }
            ps.executeBatch();
            conn.commit();
        }
        try (Connection conn = dataSource.getConnection(); Statement st = conn.createStatement()) {
            st.execute("ANALYZE");
        }
        List<String> tables = new ArrayList<>();
        tables.add("orders=" + jdbc.queryForObject("SELECT COUNT(*) FROM orders", Integer.class));
        tables.add("order_item_scan=" + jdbc.queryForObject("SELECT COUNT(*) FROM order_item_scan", Integer.class));
        log.info("seed done {}", tables);
    }
}
