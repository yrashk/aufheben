package dev.hegel;

import java.io.ByteArrayInputStream;
import java.math.BigInteger;
import java.util.List;
import java.util.zip.InflaterInputStream;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class ShortDeflateTest {
    @Test void limitHeaderCodesToSevenBits() {
        // Seed 713414 reduced to the choices that still require redistribution.
        var choices = java.util.stream.IntStream.of(
                -63, -1811, 6103, 428, 28664, -128, -2603, -2218, 32766, 417, -6769, 2983,
                -8, 12456, 27038, -2876, -371, 6469, 2019, -407, -29, -20379, -24741, 335,
                -981, -32768, 20419, -571, 17403, 8989, -3263)
            .mapToObj(BigInteger::valueOf)
            .map(x -> new TestCase.IntegerChoice(x,x,x)).toList();
        assertEquals("AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/7g+/MN78"
                   + "OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4FPg5YbtESjJeU7whf"
                   + "Lprq2mXC9bvExGzG8Y7HM96aBcLiIkw=", Tape.encode(choices));
    }

    @Test void repeatAfter4050Bytes() {
        // F262. A 4,096-byte body repeats A..K after 4,050 bytes.
        var prefix = new BigInteger("91020243411355680035258945");
        var far = prefix.add(prefix.shiftLeft(32400)).add(BigInteger.ONE.shiftLeft(32680));
        var encoded = Tape.encode(List.of(new TestCase.IntegerChoice(far,far,far)));
        assertEquals("AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW", encoded);
        assertEquals(far, new Tape(encoded).integer(far, far));
    }

    @Test void shortBodies() throws Exception {
        for (int n=0; n<=300; n++) for (int period : new int[]{1,3,7,19,37,71}) {
            byte[] raw = new byte[n+1];
            for (int i=1; i<=n; i++) raw[i]=(byte)((i%period)*131+254);
            byte[] packed=ShortDeflate.pack(raw);
            assertNotNull(packed);
            if (packed[0]==0) assertArrayEquals(raw,packed);
            else try (var stream=new InflaterInputStream(new ByteArrayInputStream(packed,1,packed.length-1))) {
                assertArrayEquals(java.util.Arrays.copyOfRange(raw,1,raw.length),stream.readAllBytes());
            }
        }
        // A 300-byte body reaches DEFLATE length 258, with no extra bits.
        var edge=BigInteger.ONE.shiftLeft(2312);
        assertEquals("AXic7cAxAQAADMIw+k7G/IsEBxggKO7RNBg2EAAw",
                     Tape.encode(List.of(new TestCase.IntegerChoice(edge,edge,edge))));
        var limit=BigInteger.ONE.shiftLeft(8104);
        assertEquals("AXic7cCxEQAACMJAODv3n9Va9iBvxd4IQBs/DjIBBg==",
                     Tape.encode(List.of(new TestCase.IntegerChoice(limit,limit,limit))));
        var x=BigInteger.ONE.shiftLeft(511).add(BigInteger.TWO);
        assertEquals("AXicpcQxAQAACALB19FWNiM6dOCGG+I+LRVhFlkAzw==",
                     Tape.encode(List.of(new TestCase.IntegerChoice(x,x,x))));
    }
}
