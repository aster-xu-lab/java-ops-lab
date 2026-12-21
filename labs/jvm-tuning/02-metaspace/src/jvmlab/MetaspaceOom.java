package jvmlab;

import java.util.ArrayList;
import java.util.List;

/**
 * 每个类用独立 ClassLoader 加载，并一直握住 ClassLoader。
 * 类卸载需要 ClassLoader 不可达；这里模拟「类加载器泄漏 → 元空间涨」。
 * 预期（设置了 MaxMetaspaceSize 时）：java.lang.OutOfMemoryError: Metaspace
 */
public final class MetaspaceOom {
    private static final List<ClassLoader> HOLD = new ArrayList<>();

    public static void main(String[] args) {
        int limit = args.length > 0 ? Integer.parseInt(args[0]) : 200_000;
        try {
            for (int i = 0; i < limit; i++) {
                DefiningClassLoader loader = new DefiningClassLoader();
                String name = "leak.Gen" + i;
                Class<?> clazz = loader.define(name, ClassBytes.emptyPublicClass(name));
                HOLD.add(loader);
                if (i > 0 && i % 500 == 0) {
                    System.out.println("loaded=" + i + " last=" + clazz.getName()
                            + " loaders=" + HOLD.size());
                }
            }
            System.out.println("DONE without OOM, loaded=" + limit);
        } catch (OutOfMemoryError e) {
            int n = HOLD.size();
            HOLD.clear();
            System.err.println("CAUGHT " + e + " loaded_loaders=" + n);
            System.exit(2);
        }
    }
}
