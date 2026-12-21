package lab.redis;

import redis.clients.jedis.Jedis;
import redis.clients.jedis.JedisPoolConfig;
import redis.clients.jedis.JedisSentinelPool;

import java.time.Duration;
import java.util.HashSet;
import java.util.Set;

/**
 * 通过 Sentinel 发现当前主节点，并在 failover 后继续读写。
 *
 * 用法：
 *   ping-get &lt;masterName&gt; &lt;key&gt; &lt;sentinelHost:port&gt;...
 */
public final class SentinelPoolDemo {

    private SentinelPoolDemo() {
    }

    public static void main(String[] args) {
        if (args.length < 4 || !"ping-get".equals(args[0])) {
            System.err.println("用法: ping-get <masterName> <key> <sentinelHost:port>...");
            System.exit(2);
        }
        String masterName = args[1];
        String key = args[2];
        Set<String> sentinels = new HashSet<>();
        for (int i = 3; i < args.length; i++) {
            sentinels.add(args[i]);
        }
        JedisPoolConfig poolConfig = new JedisPoolConfig();
        poolConfig.setMaxTotal(4);
        poolConfig.setMaxWait(Duration.ofMillis(1000));
        long start = System.nanoTime();
        try (JedisSentinelPool pool = new JedisSentinelPool(masterName, sentinels, poolConfig, 1000);
             Jedis jedis = pool.getResource()) {
            String ping = jedis.ping();
            String value = jedis.get(key);
            HostAndPortView current = HostAndPortView.from(pool);
            System.out.println("mode=sentinel-pool result=ok elapsedMs="
                    + ((System.nanoTime() - start) / 1_000_000L)
                    + " ping=" + ping
                    + " key=" + key
                    + " value=" + value
                    + " currentMaster=" + current);
        } catch (Exception e) {
            System.out.println("mode=sentinel-pool result=error elapsedMs="
                    + ((System.nanoTime() - start) / 1_000_000L)
                    + " type=" + e.getClass().getName()
                    + " msg=" + e.getMessage());
            System.exit(1);
        }
    }

    private record HostAndPortView(String hostPort) {
        static HostAndPortView from(JedisSentinelPool pool) {
            return new HostAndPortView(String.valueOf(pool.getCurrentHostMaster()));
        }

        @Override
        public String toString() {
            return hostPort;
        }
    }
}
