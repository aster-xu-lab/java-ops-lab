package com.javaops.lab.troubleshoot;

import io.micrometer.core.instrument.Gauge;
import io.micrometer.core.instrument.MeterRegistry;
import io.micrometer.core.instrument.binder.jvm.ExecutorServiceMetrics;
import org.springframework.boot.web.client.RestTemplateBuilder;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.client.RestTemplate;

import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

@Configuration
public class AppConfig {

    @Bean
    RestTemplate inventoryRestTemplate(RestTemplateBuilder builder, LabProperties props) {
        return builder
                .rootUri(props.getInventoryBaseUrl())
                .setConnectTimeout(props.getInventoryConnectTimeout())
                .setReadTimeout(props.getInventoryReadTimeout())
                .build();
    }

    @Bean
    RestTemplate inventoryFastRestTemplate(RestTemplateBuilder builder, LabProperties props) {
        return builder
                .rootUri(props.getInventoryBaseUrl())
                .setConnectTimeout(props.getInventoryConnectTimeout())
                .setReadTimeout(props.getInventoryFastReadTimeout())
                .build();
    }

    @Bean(destroyMethod = "shutdown")
    ThreadPoolExecutor bizPool(LabProperties props, MeterRegistry registry) {
        AtomicInteger seq = new AtomicInteger();
        ThreadPoolExecutor pool = new ThreadPoolExecutor(
                props.getBizPoolSize(),
                props.getBizPoolSize(),
                0L,
                TimeUnit.MILLISECONDS,
                new ArrayBlockingQueue<>(props.getBizQueueCapacity()),
                r -> {
                    Thread t = new Thread(r, "biz-pool-" + seq.incrementAndGet());
                    t.setDaemon(true);
                    return t;
                },
                new ThreadPoolExecutor.AbortPolicy());
        ExecutorServiceMetrics.monitor(registry, pool, "biz");
        Gauge.builder("biz.pool.queue.size", pool, p -> p.getQueue().size()).register(registry);
        return pool;
    }
}
