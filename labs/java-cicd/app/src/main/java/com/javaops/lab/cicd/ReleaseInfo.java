package com.javaops.lab.cicd;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.env.Environment;
import org.springframework.stereotype.Component;

/**
 * 发布元数据：版本来自制制品坐标，gitSha 由流水线注入，密钥只报告是否配置。
 */
@Component
public class ReleaseInfo {

    private final String appName;
    private final String version;
    private final String gitSha;
    private final Environment environment;
    private final String apiToken;

    public ReleaseInfo(
            @Value("${spring.application.name}") String appName,
            @Value("${app.version}") String version,
            @Value("${app.git-sha:local}") String gitSha,
            @Value("${app.api-token:}") String apiToken,
            Environment environment) {
        this.appName = appName;
        this.version = version;
        this.gitSha = gitSha;
        this.apiToken = apiToken == null ? "" : apiToken;
        this.environment = environment;
    }

    public String appName() {
        return appName;
    }

    public String version() {
        return version;
    }

    public String gitSha() {
        return gitSha;
    }

    public String[] profiles() {
        String[] active = environment.getActiveProfiles();
        return active.length == 0 ? environment.getDefaultProfiles() : active;
    }

    public boolean apiTokenConfigured() {
        return !apiToken.isBlank();
    }

    public boolean prodProfileActive() {
        for (String profile : environment.getActiveProfiles()) {
            if ("prod".equals(profile)) {
                return true;
            }
        }
        return false;
    }
}
