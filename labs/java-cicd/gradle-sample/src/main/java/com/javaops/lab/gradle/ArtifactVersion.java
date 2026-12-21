package com.javaops.lab.gradle;

/**
 * 演示 Gradle 制品坐标：group:name:version，发布后不可原地覆盖同一版本。
 */
public final class ArtifactVersion {

    private final String group;
    private final String name;
    private final String version;

    public ArtifactVersion(String group, String name, String version) {
        if (isBlank(group) || isBlank(name) || isBlank(version)) {
            throw new IllegalArgumentException("group/name/version 均不能为空");
        }
        this.group = group;
        this.name = name;
        this.version = version;
    }

    public String coordinates() {
        return group + ":" + name + ":" + version;
    }

    public boolean snapshot() {
        return version.endsWith("-SNAPSHOT");
    }

    public boolean release() {
        return !snapshot();
    }

    private static boolean isBlank(String value) {
        return value == null || value.isBlank();
    }
}
