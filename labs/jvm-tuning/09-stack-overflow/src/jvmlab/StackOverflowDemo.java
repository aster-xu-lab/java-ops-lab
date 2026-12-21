package jvmlab;

/** 无限递归打满线程栈。StackOverflowError 不是 OutOfMemoryError。 */
public final class StackOverflowDemo {
    private static int depth;

    private static void recurse() {
        depth++;
        recurse();
    }

    public static void main(String[] args) {
        try {
            recurse();
        } catch (StackOverflowError e) {
            System.err.println("CAUGHT StackOverflowError depth=" + depth);
            System.exit(3);
        }
    }
}
