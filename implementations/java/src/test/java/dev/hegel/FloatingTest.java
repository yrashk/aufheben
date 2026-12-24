package dev.hegel;

import static dev.hegel.Generators.*;
import static org.junit.jupiter.api.Assertions.*;
import org.junit.jupiter.api.Test;

class FloatingTest {
    private static final Settings SETTINGS = new Settings().seed(42).testCases(300);

    // Adapted from FloatVsDoubleTest and GenerationQualityTest in the Java binding.
    @Test void drawsAreTheRightJavaType() {
        Hegel.test(tc -> {
            assertInstanceOf(Float.class, tc.draw(floats()));
            assertInstanceOf(Double.class, tc.draw(doubles()));
        },SETTINGS);
    }

    @Test void doublesProduceValuesBeyondFloatPrecision() {
        var values = new java.util.ArrayList<Double>();
        Hegel.test(tc -> values.add(tc.draw(doubles().min(0).max(1))),SETTINGS);
        assertTrue(values.stream().anyMatch(x -> x.floatValue()!=x.doubleValue()));
    }

    @Test void floatsRespectArbitraryBounds() {
        Hegel.test(tc -> {
            float lo = tc.draw(floats().allowNan(false).allowInfinity(false), "lo");
            float hi = tc.draw(floats().allowNan(false).allowInfinity(false).min(lo), "hi");
            float value = tc.draw(floats().min(lo).max(hi), "value");
            assertTrue(lo<=value && value<=hi, () -> lo+" <= "+value+" <= "+hi);
        },SETTINGS);
    }

    @Test void doublesRespectArbitraryBounds() {
        Hegel.test(tc -> {
            double lo = tc.draw(doubles().allowNan(false).allowInfinity(false), "lo");
            double hi = tc.draw(doubles().allowNan(false).allowInfinity(false).min(lo), "hi");
            double value = tc.draw(doubles().min(lo).max(hi), "value");
            assertTrue(lo<=value && value<=hi, () -> lo+" <= "+value+" <= "+hi);
        },SETTINGS);
    }

    @Test void endpointReplay() {
        checkEndpoint("AAEAAAAC/////////8c=", -0f, -0f);
        checkEndpoint("AAEAAAAC/////////8c=", -0x1p74f, -0x1p74f);
        checkEndpoint("AAEAAAAC/v///////8c=", -0x1p74f, -0x1p76f);
    }

    private void checkEndpoint(String blob, float high, float expected) {
        var settings = new Settings().reproduceFailure(blob);
        var report = Hegel.run(tc -> {
            if (Float.compare(tc.draw(floats().max(high)), expected) == 0)
                throw new AssertionError("matched");
        }, settings);
        assertEquals(blob, report.failures().getFirst().reproduceBlob().orElseThrow());
        assertThrows(DidNotReproduceException.class, () -> Hegel.run(tc -> {
            if (Float.compare(tc.draw(floats().max(high)), expected) != 0)
                throw new AssertionError("changed");
        }, settings));
    }

    @Test void nanPayloadReplay() {
        String blob = "AAEAAAACJ0kXcH0l/38=";
        for (int width : new int[]{32,64}) {
            var report = Hegel.run(tc -> {
                if (width==32) tc.draw(floats());
                else tc.draw(doubles());
                throw new AssertionError("NaN");
            },new Settings().reproduceFailure(blob));
            var failure = report.failures().getFirst();
            var value = (Number)failure.draws().get("draw_1");
            assertEquals(width==32 ? 0x7fff257d60000000L : 0x7fff257d70174927L,
                Double.doubleToRawLongBits(value.doubleValue()));
            assertEquals(blob,failure.reproduceBlob().orElseThrow());
        }
        assertThrows(DidNotReproduceException.class, () ->
            new TestCase(null,new Tape(blob)).draw(doubles().allowNan(false)));
    }

    @Test void replayPreservesAllRawBits() {
        Hegel.test(tc -> {
            var a = tc.draw(floats());
            var b = tc.draw(doubles());
            var tape = new Tape(Tape.encode(tc.choices));
            var replay = new TestCase(null,tape);
            assertEquals(Float.floatToRawIntBits(a),Float.floatToRawIntBits(replay.draw(floats())));
            assertEquals(Double.doubleToRawLongBits(b),Double.doubleToRawLongBits(replay.draw(doubles())));
            tape.finish();
            assertEquals(tc.choices,replay.choices);
        },SETTINGS);
    }

    @Test void exclusiveZeroSkipsBothSigns() {
        Hegel.test(tc -> {
            assertEquals(Float.MIN_VALUE, tc.draw(floats().minValueExclusive(-0f).max(Float.MIN_VALUE)));
            assertEquals(-Double.MIN_VALUE, tc.draw(doubles().min(-Double.MIN_VALUE).maxValueExclusive(0.0)));
        },SETTINGS);
    }

    @Test void invalidBoundsAndExclusiveEndpoints() {
        assertThrows(IllegalArgumentException.class, () -> doubles().min(0.).max(-0.));
        assertThrows(IllegalArgumentException.class, () -> floats().max(Float.NaN));
        assertThrows(IllegalArgumentException.class, () -> doubles().min(0).allowNan(true));
        Hegel.test(tc -> {
            double x = tc.draw(doubles().minValueExclusive(1).maxValueExclusive(2));
            assertTrue(x>1 && x<2);
        },SETTINGS);
    }
}
