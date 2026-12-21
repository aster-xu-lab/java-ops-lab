package jvmlab;

import java.io.ByteArrayOutputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;

/**
 * 生成「只有默认构造器的 public 类」字节码，供元空间实验在运行时 defineClass。
 * 不依赖 ASM 等第三方库。
 */
public final class ClassBytes {
    private ClassBytes() {}

    public static byte[] emptyPublicClass(String binaryName) {
        String internal = binaryName.replace('.', '/');
        try {
            ByteArrayOutputStream buf = new ByteArrayOutputStream();
            DataOutputStream out = new DataOutputStream(buf);
            out.writeInt(0xCAFEBABE);
            out.writeShort(0); // minor
            out.writeShort(52); // major: Java 8，JDK 21 仍可加载
            out.writeShort(10); // constant_pool_count = 9 项 + 1

            // #1 Methodref Object.<init>
            out.writeByte(10);
            out.writeShort(2);
            out.writeShort(3);
            // #2 Class java/lang/Object
            out.writeByte(7);
            out.writeShort(6);
            // #3 NameAndType <init>:()V
            out.writeByte(12);
            out.writeShort(7);
            out.writeShort(8);
            // #4 Class this
            out.writeByte(7);
            out.writeShort(5);
            writeUtf8(out, internal); // #5
            writeUtf8(out, "java/lang/Object"); // #6
            writeUtf8(out, "<init>"); // #7
            writeUtf8(out, "()V"); // #8
            writeUtf8(out, "Code"); // #9

            out.writeShort(0x0021); // public + super
            out.writeShort(4); // this
            out.writeShort(2); // super
            out.writeShort(0); // interfaces
            out.writeShort(0); // fields
            out.writeShort(1); // methods

            out.writeShort(0x0001); // public
            out.writeShort(7); // <init>
            out.writeShort(8); // ()V
            out.writeShort(1); // attributes
            out.writeShort(9); // Code
            out.writeInt(17);
            out.writeShort(1); // max_stack
            out.writeShort(1); // max_locals
            out.writeInt(5);
            out.writeByte(0x2A); // aload_0
            out.writeByte(0xB7); // invokespecial
            out.writeShort(1);
            out.writeByte(0xB1); // return
            out.writeShort(0); // exceptions
            out.writeShort(0); // code attributes
            out.writeShort(0); // class attributes
            out.flush();
            return buf.toByteArray();
        } catch (IOException e) {
            throw new IllegalStateException(e);
        }
    }

    private static void writeUtf8(DataOutputStream out, String s) throws IOException {
        byte[] bytes = s.getBytes(StandardCharsets.UTF_8);
        out.writeByte(1);
        out.writeShort(bytes.length);
        out.write(bytes);
    }
}
