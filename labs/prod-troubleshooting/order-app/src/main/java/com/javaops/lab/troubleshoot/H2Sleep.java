package com.javaops.lab.troubleshoot;

/**
 * 注册为 H2 ALIAS，让「慢 SQL」在实验里有可控耗时，同时连接仍被占用。
 */
public final class H2Sleep {

    private H2Sleep() {
    }

    public static int sleepMs(int ms) throws InterruptedException {
        Thread.sleep(Math.max(ms, 0));
        return ms;
    }
}
