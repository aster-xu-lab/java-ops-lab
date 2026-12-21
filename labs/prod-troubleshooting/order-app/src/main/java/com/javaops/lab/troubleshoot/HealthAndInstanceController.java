package com.javaops.lab.troubleshoot;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

import java.lang.management.ManagementFactory;
import java.util.LinkedHashMap;
import java.util.Map;

@RestController
public class HealthAndInstanceController {

    private final LabProperties props;
    private final LeakStore leakStore;

    public HealthAndInstanceController(LabProperties props, LeakStore leakStore) {
        this.props = props;
        this.leakStore = leakStore;
    }

    @GetMapping("/api/ok")
    public Map<String, Object> ok() {
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("status", "OK");
        body.put("instanceId", props.getInstanceId());
        return body;
    }

    @GetMapping("/api/instance")
    public Map<String, Object> instance() {
        Runtime rt = Runtime.getRuntime();
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("instanceId", props.getInstanceId());
        body.put("pid", ProcessHandle.current().pid());
        body.put("heapUsedBytes", rt.totalMemory() - rt.freeMemory());
        body.put("heapMaxBytes", rt.maxMemory());
        body.put("leakChunks", leakStore.chunkCount());
        body.put("leakBytes", leakStore.heldBytes());
        body.put("uptimeMs", ManagementFactory.getRuntimeMXBean().getUptime());
        return body;
    }
}
