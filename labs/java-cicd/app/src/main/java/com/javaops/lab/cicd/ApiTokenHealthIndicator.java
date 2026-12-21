package com.javaops.lab.cicd;

import org.springframework.boot.actuate.health.Health;
import org.springframework.boot.actuate.health.HealthIndicator;
import org.springframework.stereotype.Component;

/**
 * 生产就绪检查：prod 环境必须配置 API Token。不把密钥值写进健康详情。
 */
@Component
public class ApiTokenHealthIndicator implements HealthIndicator {

    private final ReleaseInfo releaseInfo;

    public ApiTokenHealthIndicator(ReleaseInfo releaseInfo) {
        this.releaseInfo = releaseInfo;
    }

    @Override
    public Health health() {
        if (releaseInfo.prodProfileActive() && !releaseInfo.apiTokenConfigured()) {
            return Health.down()
                    .withDetail("reason", "prod 环境缺少 APP_API_TOKEN")
                    .build();
        }
        return Health.up()
                .withDetail("apiTokenConfigured", releaseInfo.apiTokenConfigured())
                .build();
    }
}
