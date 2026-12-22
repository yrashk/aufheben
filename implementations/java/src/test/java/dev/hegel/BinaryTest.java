package dev.hegel;

import static dev.hegel.Generators.*;
import static org.junit.jupiter.api.Assertions.*;
import org.junit.jupiter.api.Test;

class BinaryTest {
    // Adapted from the Java binding's GenerationQualityTest.
    @Test void binaryRespectsArbitrarySizeBounds() {
        Hegel.test(tc -> {
            int min = tc.draw(integers().min(0).max(30), "min");
            int max = tc.draw(integers().min(min).max(30), "max");
            byte[] value = tc.draw(binary().minSize(min).maxSize(max), "value");
            assertTrue(min<=value.length && value.length<=max);
        },new Settings().seed(42).testCases(200));
    }

    @Test void printSignedBytes() {
        var printer = new PrettyPrinter(true);
        printer.repr(new byte[]{0,-128,127,-1});
        assertEquals("new byte[] {0, -128, 127, -1}",printer.toString());
    }

    @Test void defaultLimits() {
        Hegel.test(tc -> {
            assertTrue(tc.draw(binary()).length<=100);
            assertEquals(100,tc.draw(binary().minSize(100)).length);
            int n = tc.draw(binary().minSize(101)).length;
            assertTrue(n>=101 && n<=201);
        },new Settings().seed(0).testCases(128));
    }

    @Test void rejectBadSizesAndTapes() {
        assertThrows(IllegalArgumentException.class, () -> binary().maxSize(-1));
        assertThrows(IllegalArgumentException.class, () -> binary().minSize(3).maxSize(2));
        for (String blob : new String[]{"AAEAAAADAQAAAAA=", "AAEAAAAD/////wA=", "AAEAAAADAgAAAAA="}) {
            assertThrows(DidNotReproduceException.class, () ->
                new Tape(blob).bytes(2,256));
        }
    }

    @Test void replayOriginalByteFailures() {
        for (int n : new int[]{1,40}) {
            String blob = n==1 ? "AAEAAAADAQAAAAA=" : "AXicjcABDQAACAKwO8vQPyEV+OFjVwfJAC0=";
            var result = Hegel.run(tc -> {
                tc.draw(binary().minSize(n).maxSize(n));
                throw new AssertionError("byte sequence");
            },new Settings().reproduceFailure(blob));
            assertEquals(RunStatus.FAILED,result.status());
            var failure = result.failures().getFirst();
            assertArrayEquals(new byte[n], (byte[])failure.draws().get("draw_1"));
            assertEquals(blob,failure.reproduceBlob().orElseThrow());
        }
    }

    @Test void recordedChoiceSurvivesArrayMutation() {
        Hegel.test(tc -> {
            var generator = binary().minSize(1).maxSize(256);
            byte[] value = tc.draw(generator);
            byte[] original = value.clone();
            value[0] ^= 1;
            var tape = new Tape(Tape.encode(tc.choices));
            var replay = new TestCase(null,tape);
            assertArrayEquals(original,replay.draw(generator));
            tape.finish();
            assertEquals(tc.choices,replay.choices);
        },new Settings().seed(42).testCases(128));
    }
}
