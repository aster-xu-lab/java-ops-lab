package jvmlab;

/** 把字节数组定义成类。持有 ClassLoader 不释放时，类元数据会留在元空间。 */
public final class DefiningClassLoader extends ClassLoader {
    public DefiningClassLoader() {
        super(DefiningClassLoader.class.getClassLoader());
    }

    public Class<?> define(String binaryName, byte[] bytes) {
        return defineClass(binaryName, bytes, 0, bytes.length);
    }
}
