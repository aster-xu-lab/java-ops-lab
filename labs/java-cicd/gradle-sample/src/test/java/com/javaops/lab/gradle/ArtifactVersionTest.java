package com.javaops.lab.gradle;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;

class ArtifactVersionTest {

    @Test
    void releaseCoordinates() {
        ArtifactVersion version = new ArtifactVersion("com.javaops.lab", "cicd-demo", "1.0.0");
        assertEquals("com.javaops.lab:cicd-demo:1.0.0", version.coordinates());
        assertTrue(version.release());
        assertFalse(version.snapshot());
    }

    @Test
    void snapshotDetected() {
        ArtifactVersion version = new ArtifactVersion("com.javaops.lab", "cicd-demo", "1.0.1-SNAPSHOT");
        assertTrue(version.snapshot());
    }

    @Test
    void blankRejected() {
        assertThrows(IllegalArgumentException.class,
                () -> new ArtifactVersion("com.javaops.lab", "cicd-demo", " "));
    }
}
