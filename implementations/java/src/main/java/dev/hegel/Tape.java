package dev.hegel;

import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.Base64;
import java.util.List;
import java.util.zip.DataFormatException;
import java.util.zip.Deflater;
import java.util.zip.Inflater;

final class Tape {
    private static final int LIMIT = 64 << 20;
    private final ByteBuffer data;

    Tape(String encoded) {
        byte[] bytes = Base64.getDecoder().decode(encoded);
        if (bytes.length < 2 || (bytes[0] != 0 && bytes[0] != 1))
            throw new IllegalArgumentException("Invalid tape header");
        data = (bytes[0] == 1 ? inflate(bytes) : ByteBuffer.wrap(bytes, 1, bytes.length-1))
            .order(ByteOrder.LITTLE_ENDIAN);
        if (data.remaining() < 4 || data.remaining() > LIMIT)
            throw new IllegalArgumentException("Invalid tape size");
        int count = data.getInt();
        if (count < 0 || count * 2L != data.remaining())
            throw new IllegalArgumentException("Expected Boolean choices");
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
            if (z.getRemaining() != 0) throw new IllegalArgumentException("Trailing bytes");
            return ByteBuffer.wrap(output.toByteArray());
        } catch (DataFormatException e) {
            throw new IllegalArgumentException("Invalid compressed tape", e);
        } finally {
            z.end();
        }
    }

    boolean next(double p) {
        if (data.remaining() < 2 || data.get() != 1)
            throw new DidNotReproduceException("Expected Boolean");
        int bit = data.get();
        if ((bit != 0 && bit != 1) || (p == 1 && bit == 0) || (p == 0 && bit == 1))
            throw new DidNotReproduceException("Incompatible Boolean");
        return bit == 1;
    }

    void finish() {
        if (data.hasRemaining()) throw new DidNotReproduceException("Unused choices");
    }

    static String encode(List<TestCase.Choice> choices) {
        var raw = ByteBuffer.allocate(5 + choices.size()*2).order(ByteOrder.LITTLE_ENDIAN);
        raw.put((byte)0).putInt(choices.size());
        for (var c : choices) raw.put((byte)1).put((byte)(c.value() ? 1 : 0));
        Deflater z = new Deflater(6);
        try {
            z.setInput(raw.array(), 1, raw.position()-1);
            z.finish();
            byte[] packed = new byte[raw.position()];
            packed[0] = 1;
            int size = 1 + z.deflate(packed, 1, packed.length-1);
            if (z.finished() && size < raw.position())
                return Base64.getEncoder().encodeToString(java.util.Arrays.copyOf(packed, size));
            return Base64.getEncoder().encodeToString(raw.array());
        } finally {
            z.end();
        }
    }
}
