package dev.hegel;

import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;
import java.math.BigInteger;
import java.nio.ByteOrder;
import java.util.Base64;
import java.util.List;
import java.util.zip.DataFormatException;
import java.util.zip.Deflater;
import java.util.zip.Inflater;

final class Tape {
    private static final int LIMIT = 64 << 20;
    private final ByteBuffer data;
    private int count;

    Tape(String encoded) {
        byte[] bytes = Base64.getDecoder().decode(encoded);
        if (bytes.length < 2 || (bytes[0] != 0 && bytes[0] != 1))
            throw new IllegalArgumentException("Invalid tape header");
        data = (bytes[0] == 1 ? inflate(bytes) : ByteBuffer.wrap(bytes, 1, bytes.length-1))
            .order(ByteOrder.LITTLE_ENDIAN);
        if (data.remaining() < 4 || data.remaining() > LIMIT)
            throw new IllegalArgumentException("Invalid tape size");
        count = data.getInt();
        if (count < 0 || count * 2L > data.remaining())
            throw new IllegalArgumentException("Invalid choice count");
    }

    private static ByteBuffer inflate(byte[] bytes) {
        Inflater z = new Inflater();
        try {
            z.setInput(bytes, 1, bytes.length-1);
            var output = new ByteArrayOutputStream();
            byte[] chunk = new byte[8192];
            while (!z.finished()) {
                int n = z.inflate(chunk);
                if (n == 0 || n + output.size() > LIMIT)
                    throw new IllegalArgumentException("Invalid compressed tape");
                output.write(chunk, 0, n);
            }
            return ByteBuffer.wrap(output.toByteArray());
        } catch (DataFormatException e) {
            throw new IllegalArgumentException("Invalid compressed tape", e);
        } finally {
            z.end();
        }
    }

    int remainingChoices() { return count; }

    double floating() {
        if (count--<=0 || data.remaining()<9 || data.get()!=2)
            throw new DidNotReproduceException("Expected float");
        return Double.longBitsToDouble(data.getLong());
    }

    private int textLength(int min, int max) {
        if (count--<=0 || data.remaining()<5 || data.get()!=4)
            throw new DidNotReproduceException("Expected string");
        int n = data.getInt();
        if (n<min || n>max || n>data.remaining()/4)
            throw new DidNotReproduceException("Invalid string length");
        return n;
    }

    String text(int min, int max, TextDomain domain) {
        int n = textLength(min, max);
        var value = new StringBuilder(n);
        for (int i=0; i<n; i++) {
            int scalar = data.getInt();
            if (!Character.isValidCodePoint(scalar) || scalar>=0xd800 && scalar<=0xdfff)
                throw new DidNotReproduceException("Invalid scalar");
            value.appendCodePoint(scalar);
        }
        String result = value.toString();
        if (domain != null && !domain.contains(result)) throw new DidNotReproduceException("Outside alphabet");
        return result;
    }

    byte[] bytes(int min, int max) {
        if (count-- <= 0 || data.remaining()<5 || data.get()!=3)
            throw new DidNotReproduceException("Expected bytes");
        int n = data.getInt();
        if (n<min || n>max || n>data.remaining())
            throw new DidNotReproduceException("Invalid byte length");
        byte[] result = new byte[n];
        data.get(result);
        return result;
    }

    boolean next(double p) {
        if (count-- <= 0 || data.remaining() < 2 || data.get() != 1)
            throw new DidNotReproduceException("Expected Boolean");
        int bit = data.get() == 0 ? 0 : 1;
        if ((p == 1 && bit == 0) || (p == 0 && bit == 1))
            throw new DidNotReproduceException("Incompatible Boolean");
        return bit == 1;
    }

    BigInteger integer(BigInteger lo, BigInteger hi) {
        if (count-- <= 0 || data.remaining()<2 || data.get()!=0)
            throw new DidNotReproduceException("Expected integer");
        int sub = Byte.toUnsignedInt(data.get());
        if (sub>10 || (sub==10 && data.remaining()<4))
            throw new DidNotReproduceException("Invalid integer tag or length");
        int size = sub==10 ? data.getInt() : 1 << (sub%5);
        if (size<0 || size>data.remaining()) throw new DidNotReproduceException("Invalid size");
        byte[] bytes = new byte[size];
        for (int i=size-1; i>=0; i--) bytes[i] = data.get();
        BigInteger value = size==0 ? BigInteger.ZERO :
            sub>=5 && sub<10 ? new BigInteger(1,bytes) : new BigInteger(bytes);
        if ((lo!=null && value.compareTo(lo)<0) || (hi!=null && value.compareTo(hi)>0))
            throw new DidNotReproduceException("Incompatible integer");
        return value;
    }

    private Tape(ByteBuffer body, int count) {
        data = body;
        this.count = count;
    }

    // A parent may resume before the child consumes any choices. Reserve
    // the entire subtree now, and give its reader an independent cursor.
    Tape branch(int depth) {
        if (count--<=0 || data.remaining()<5 || data.get()!=5)
            throw new DidNotReproduceException("Expected clone");
        int size = data.getInt();
        var cursor = data.slice().order(ByteOrder.LITTLE_ENDIAN);
        var scanner = new Tape(cursor,size);
        scanner.finish(depth+1);
        data.position(data.position()+cursor.position());
        return new Tape(cursor.flip(),size);
    }

    void finish() {
        finish(0);
    }

    private void finish(int depth) {
        // Decoding is lazy. Validate the unused suffix without imposing
        // generator constraints on choices the callback never requested.
        while (count>0 && data.hasRemaining()) {
            skipChoice(depth);
        }
        if (count!=0) throw new DidNotReproduceException("Invalid choice count");
    }

    // A forced tree or collection decision consumes a slot if present. Validate its
    // encoding without imposing the Boolean constraint on the old value.
    void forcedSlot() {
        if (count > 0) skipChoice(0);
    }

    private void skipChoice(int depth) {
        if (!data.hasRemaining()) throw new DidNotReproduceException("Truncated choice");
        switch (data.get(data.position())) {
            case 0 -> integer(null, null);
            case 1 -> next(0.5);
            case 2 -> floating();
            case 3 -> bytes(0, Integer.MAX_VALUE);
            case 4 -> {
                // A skipped text record contains opaque u32 words. Validate
                // scalar values only if a draw consumes the string.
                int words = textLength(0, Integer.MAX_VALUE);
                data.position(data.position() + 4 * words);
            }
            case 5 -> {
                if (depth >= 100 || data.remaining() < 5)
                    throw new DidNotReproduceException("Invalid clone");
                data.get();
                int remaining = count - 1;
                count = data.getInt();
                finish(depth + 1);
                count = remaining;
            }
            default -> throw new DidNotReproduceException("Unknown choice type");
        }
    }

    private static void writeInt(ByteArrayOutputStream out, int n) {
        for (int i=0; i<32; i+=8) out.write(n >>> i);
    }

    static String encode(List<? extends TestCase.Node> choices) {
        var out = new ByteArrayOutputStream();
        out.write(0);
        writeChoices(out,choices);
        return compress(out.toByteArray());
    }

    private static void writeChoices(ByteArrayOutputStream out, List<? extends TestCase.Node> choices) {
        writeInt(out,choices.size());
        for (var node : choices) {
            switch (node) {
                case TestCase.Branch c -> {
                    out.write(5);
                    writeChoices(out,c.child().choices);
                }
                case TestCase.FloatChoice c -> {
                    out.write(2);
                    writeInt(out,(int)c.bits());
                    writeInt(out,(int)(c.bits()>>>32));
                }
                case TestCase.TextChoice c -> {
                    out.write(4);
                    String s = c.value();
                    writeInt(out,s.codePointCount(0,s.length()));
                    s.codePoints().forEach(cp -> writeInt(out,cp));
                }
                case TestCase.ByteChoice c -> {
                    out.write(3);
                    byte[] bytes = c.value();
                    writeInt(out,bytes.length);
                    out.writeBytes(bytes);
                }
                case TestCase.Choice c -> {
                    out.write(1);
                    out.write(c.value() ? 1 : 0);
                }
                case TestCase.IntegerChoice c -> {
                    out.write(0);
                    out.write(10);
                    byte[] bytes = c.value().toByteArray();
                    writeInt(out,bytes.length);
                    for (int i=bytes.length-1; i>=0; i--) out.write(bytes[i]);
                }
            }
        }
    }

    private static String compress(byte[] raw) {
        byte[] block = ShortDeflate.pack(raw);
        if (block != null) return Base64.getEncoder().encodeToString(block);
        Deflater z = new Deflater(6);
        try {
            z.setInput(raw, 1, raw.length-1);
            z.finish();
            byte[] packed = new byte[raw.length];
            packed[0] = 1;
            int size = 1 + z.deflate(packed, 1, packed.length-1);
            if (z.finished() && size < raw.length)
                return Base64.getEncoder().encodeToString(java.util.Arrays.copyOf(packed, size));
            return Base64.getEncoder().encodeToString(raw);
        } finally {
            z.end();
        }
    }
}
