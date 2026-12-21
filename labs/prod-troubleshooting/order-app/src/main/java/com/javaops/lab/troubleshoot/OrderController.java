package com.javaops.lab.troubleshoot;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.client.ResourceAccessException;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestTemplate;

import java.util.LinkedHashMap;
import java.util.Map;

@RestController
@RequestMapping("/api/order")
public class OrderController {

    private static final Logger log = LoggerFactory.getLogger(OrderController.class);

    private final RestTemplate inventoryRestTemplate;
    private final RestTemplate inventoryFastRestTemplate;
    private final LabProperties props;

    public OrderController(
            @Qualifier("inventoryRestTemplate") RestTemplate inventoryRestTemplate,
            @Qualifier("inventoryFastRestTemplate") RestTemplate inventoryFastRestTemplate,
            LabProperties props) {
        this.inventoryRestTemplate = inventoryRestTemplate;
        this.inventoryFastRestTemplate = inventoryFastRestTemplate;
        this.props = props;
    }

    /**
     * 同步调用库存。fastFail=true 时走 400ms 读超时，用来对照「止血：缩短超时」。
     */
    @GetMapping("/detail")
    public ResponseEntity<Map<String, Object>> detail(
            @RequestParam(defaultValue = "ORD-1001") String orderId,
            @RequestParam(defaultValue = "false") boolean fastFail) {
        long started = System.currentTimeMillis();
        String sku = "SKU-" + orderId;
        RestTemplate client = fastFail ? inventoryFastRestTemplate : inventoryRestTemplate;
        try {
            @SuppressWarnings("unchecked")
            Map<String, Object> stock = client.getForObject(
                    "/api/inventory/stock?sku={sku}", Map.class, sku);
            Map<String, Object> ok = new LinkedHashMap<>();
            ok.put("orderId", orderId);
            ok.put("instanceId", props.getInstanceId());
            ok.put("sku", sku);
            ok.put("inventory", stock == null ? Map.of() : stock);
            ok.put("fastFail", fastFail);
            ok.put("elapsedMs", System.currentTimeMillis() - started);
            return ResponseEntity.ok(ok);
        } catch (ResourceAccessException ex) {
            log.warn("inventory timeout orderId={} fastFail={} err={}", orderId, fastFail, ex.toString());
            return error(504, orderId, "inventory_timeout", ex.getMessage(), started, fastFail);
        } catch (RestClientException ex) {
            log.warn("inventory call failed orderId={} err={}", orderId, ex.toString());
            return error(502, orderId, "inventory_unavailable", ex.getMessage(), started, fastFail);
        }
    }

    private ResponseEntity<Map<String, Object>> error(
            int status, String orderId, String error, String message, long started, boolean fastFail) {
        Map<String, Object> err = new LinkedHashMap<>();
        err.put("orderId", orderId);
        err.put("instanceId", props.getInstanceId());
        err.put("error", error);
        err.put("message", message);
        err.put("fastFail", fastFail);
        err.put("elapsedMs", System.currentTimeMillis() - started);
        return ResponseEntity.status(status).body(err);
    }
}
