package dev.hegel;

import static dev.hegel.Generators.*;
import static org.junit.jupiter.api.Assertions.*;
import java.math.BigInteger;
import java.util.List;
import java.util.function.Consumer;
import org.junit.jupiter.api.Test;

class BranchTest {
    @Test void nestedThreshold() {
        var source = bigIntegers().min(BigInteger.ZERO).max(BigInteger.valueOf(100));
        Consumer<TestCase> body = tc -> {
            var x = tc.branch().branch().draw(source);
            if (x.intValueExact() >= 17) throw new AssertionError();
        };
        for (int seed=0;seed<12;seed++) {
            var failure = Hegel.run(body,new Settings().seed(seed).testCases(80)).failures().getFirst();
            assertEquals(BigInteger.valueOf(17),failure.draws().get("draw_1"));
            var replay = new Settings().reproduceFailure(failure.reproduceBlob().orElseThrow());
            assertEquals(failure.draws(),Hegel.run(body,replay).failures().getFirst().draws());
            assertThrows(DidNotReproduceException.class,() -> Hegel.run(tc -> {
                if (tc.branch().branch().draw(source).intValueExact() >= 18) throw new AssertionError();
            },replay));
        }
    }

    @Test void independentCursors() {
        var tc = new TestCase(new Stream(5).spawn(),null);
        var first = tc.branch();
        var second = tc.branch();
        var b = second.draw(booleans());
        var x = first.generateInteger(1,100);
        var y = tc.generateInteger(20,30);
        var blob = Tape.encode(tc.choices);
        var tape = new Tape(blob);
        var root = new TestCase(null,tape);
        var left = root.branch();
        var right = root.branch();
        assertEquals(y,root.generateInteger(20,30));
        assertEquals(x,left.generateInteger(1,100));
        assertEquals(b,right.draw(booleans()));
        assertEquals(List.of(b),List.copyOf(root.draws.values()));
        assertEquals(blob,Tape.encode(root.choices));
        assertThrows(DidNotReproduceException.class,() -> left.generateInteger(1,100));
        assertThrows(DidNotReproduceException.class,() -> new Tape(blob).integer(null,null));
        tape.finish();
    }
}
