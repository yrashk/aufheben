package dev.hegel;

import static dev.hegel.Generators.*;
import static org.junit.jupiter.api.Assertions.*;
import org.junit.jupiter.api.Test;

class TextTest {
    // Adapted from GenerationQualityTest in the MIT Java frontend.
    @Test void textRespectsArbitrarySizeBounds() {
        Hegel.test(tc -> {
            int min = tc.draw(integers().min(0).max(30), "min");
            int max = tc.draw(integers().min(min).max(30), "max");
            String value = tc.draw(text().minSize(min).maxSize(max), "value");
            int count = value.codePointCount(0,value.length());
            assertTrue(min<=count && count<=max);
        },new Settings().seed(42).testCases(200));
    }

    @Test void originalEmptyAlphabetPolicy() {
        var empty = text().alphabet("");
        var settings = new Settings().seed(0).testCases(1);
        Hegel.test(tc -> assertEquals("",tc.draw(empty.maxSize(0))),settings);
        assertThrows(InvalidArgument.class, () -> Hegel.run(tc -> tc.draw(empty.maxSize(1)),settings));
        assertThrows(IllegalArgumentException.class, () -> empty.codec("ascii"));
    }

    @Test void replayOriginalTextFailures() {
        for (int n : new int[]{1,20}) {
            String blob = n==1 ? "AAEAAAAEAQAAALIDAAA=" : "AXicrcRBEQAACALBczSC/UOQEELw2B3gPmm7DFpgDj4=";
            var result = Hegel.run(tc -> {
                tc.draw(text().alphabet("🙂β").minSize(n).maxSize(n));
                throw new AssertionError("Unicode sequence");
            },new Settings().reproduceFailure(blob));
            assertEquals(RunStatus.FAILED,result.status());
            var failure = result.failures().getFirst();
            assertEquals("β".repeat(n),failure.draws().get("draw_1"));
            assertEquals(blob,failure.reproduceBlob().orElseThrow());
        }
    }

    @Test void scalarReplay() {
        Hegel.test(tc -> {
            var generator = text().alphabet("🙂🙂𝄞").minSize(1).maxSize(128);
            String value = tc.draw(generator);
            assertEquals(2*value.codePointCount(0,value.length()),value.length());
            String blob = Tape.encode(tc.choices);
            var tape = new Tape(blob);
            assertEquals(value,new TestCase(null,tape).draw(generator));
            tape.finish();
            assertThrows(DidNotReproduceException.class, () ->
                new TestCase(null,new Tape(blob)).draw(text().alphabet("x").maxSize(128)));
        },new Settings().seed(42).testCases(128));
    }

    @Test void categoriesAndRestrictions() {
        var digits = characters().codec("ascii").categories("Nd").excludeCharacters("3");
        var lower = characters().codepoints(65,122).categories("L").excludeCategories("Lu");
        Hegel.test(tc -> {
            assertTrue(tc.draw(digits).matches("[012456789]"));
            assertTrue(tc.draw(lower).matches("[a-z]"));
        },new Settings().seed(42).testCases(128));
    }
}
