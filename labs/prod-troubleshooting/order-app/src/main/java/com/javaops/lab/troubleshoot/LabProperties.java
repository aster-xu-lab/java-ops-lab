package com.javaops.lab.troubleshoot;

import org.springframework.boot.context.properties.ConfigurationProperties;

import java.time.Duration;

@ConfigurationProperties(prefix = "lab")
public class LabProperties {

    private String instanceId = "a";
    private String inventoryBaseUrl = "http://127.0.0.1:18081";
    private Duration inventoryConnectTimeout = Duration.ofSeconds(1);
    private Duration inventoryReadTimeout = Duration.ofSeconds(8);
    private Duration inventoryFastReadTimeout = Duration.ofMillis(400);
    private int dbSeedRows = 80000;
    private int bizPoolSize = 2;
    private int bizQueueCapacity = 4;

    public String getInstanceId() {
        return instanceId;
    }

    public void setInstanceId(String instanceId) {
        this.instanceId = instanceId;
    }

    public String getInventoryBaseUrl() {
        return inventoryBaseUrl;
    }

    public void setInventoryBaseUrl(String inventoryBaseUrl) {
        this.inventoryBaseUrl = inventoryBaseUrl;
    }

    public Duration getInventoryConnectTimeout() {
        return inventoryConnectTimeout;
    }

    public void setInventoryConnectTimeout(Duration inventoryConnectTimeout) {
        this.inventoryConnectTimeout = inventoryConnectTimeout;
    }

    public Duration getInventoryReadTimeout() {
        return inventoryReadTimeout;
    }

    public void setInventoryReadTimeout(Duration inventoryReadTimeout) {
        this.inventoryReadTimeout = inventoryReadTimeout;
    }

    public Duration getInventoryFastReadTimeout() {
        return inventoryFastReadTimeout;
    }

    public void setInventoryFastReadTimeout(Duration inventoryFastReadTimeout) {
        this.inventoryFastReadTimeout = inventoryFastReadTimeout;
    }

    public int getDbSeedRows() {
        return dbSeedRows;
    }

    public void setDbSeedRows(int dbSeedRows) {
        this.dbSeedRows = dbSeedRows;
    }

    public int getBizPoolSize() {
        return bizPoolSize;
    }

    public void setBizPoolSize(int bizPoolSize) {
        this.bizPoolSize = bizPoolSize;
    }

    public int getBizQueueCapacity() {
        return bizQueueCapacity;
    }

    public void setBizQueueCapacity(int bizQueueCapacity) {
        this.bizQueueCapacity = bizQueueCapacity;
    }
}
