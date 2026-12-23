package dev.hegel;

import java.io.ByteArrayInputStream;
import java.math.BigInteger;
import java.util.List;
import java.util.zip.InflaterInputStream;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class ShortDeflateTest {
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
