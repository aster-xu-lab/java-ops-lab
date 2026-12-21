package com.javaops.lab.troubleshoot;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.context.properties.EnableConfigurationProperties;

@SpringBootApplication
@EnableConfigurationProperties(LabProperties.class)
public class TroubleshootApplication {

    public static void main(String[] args) {
        SpringApplication.run(TroubleshootApplication.class, args);
    }
}
