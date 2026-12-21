package com.javaops.lab.cicd;

import java.util.LinkedHashMap;
import java.util.Map;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class VersionController {

    private final ReleaseInfo releaseInfo;

    public VersionController(ReleaseInfo releaseInfo) {
        this.releaseInfo = releaseInfo;
    }

    @GetMapping("/api/version")
    public Map<String, Object> version() {
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("name", releaseInfo.appName());
        body.put("version", releaseInfo.version());
        body.put("gitSha", releaseInfo.gitSha());
        body.put("profiles", releaseInfo.profiles());
        body.put("apiTokenConfigured", releaseInfo.apiTokenConfigured());
        return body;
    }
}
