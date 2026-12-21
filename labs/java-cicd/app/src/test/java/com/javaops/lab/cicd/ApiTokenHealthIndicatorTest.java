package com.javaops.lab.cicd;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;
import org.springframework.boot.actuate.health.Health;
import org.springframework.mock.env.MockEnvironment;

class ApiTokenHealthIndicatorTest {

    @Test
    void prodWithoutTokenIsDown() {
        MockEnvironment env = new MockEnvironment();
        env.setActiveProfiles("prod");
        ReleaseInfo info = new ReleaseInfo("cicd-demo", "1.0.0", "abc", "", env);
        Health health = new ApiTokenHealthIndicator(info).health();
        assertThat(health.getStatus().getCode()).isEqualTo("DOWN");
    }

    @Test
    void prodWithTokenIsUp() {
        MockEnvironment env = new MockEnvironment();
        env.setActiveProfiles("prod");
        ReleaseInfo info = new ReleaseInfo("cicd-demo", "1.0.0", "abc", "demo-token", env);
        Health health = new ApiTokenHealthIndicator(info).health();
        assertThat(health.getStatus().getCode()).isEqualTo("UP");
        assertThat(health.getDetails()).doesNotContainValue("demo-token");
    }

    @Test
    void devWithoutTokenIsUp() {
        MockEnvironment env = new MockEnvironment();
        env.setActiveProfiles("dev");
        ReleaseInfo info = new ReleaseInfo("cicd-demo", "1.0.0", "local", "", env);
        Health health = new ApiTokenHealthIndicator(info).health();
        assertThat(health.getStatus().getCode()).isEqualTo("UP");
    }
}
