package dev.hegel;

import static dev.hegel.Generators.integers;
import static dev.hegel.Generators.lists;
import static dev.hegel.Generators.recursive;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.List;
import org.junit.jupiter.api.Test;

class RecursiveGeneratorTest {
    private static final Settings SETTINGS = new Settings().seed(42);

    @Test
    void completedAttemptHasAlreadyBeenDiscarded() {
        var tree = recursive(integers().min(0).max(1).map(v -> (Object)v), child ->
                new dev.hegel.generators.TupleGenerator<>(List.of(child, child), parts -> parts))
                .maxDepth(1).maxLeaves(3);
        var settings = new Settings().seed(7).testCases(1);
        Hegel.test(tc -> assertEquals(List.of(0, 0), tc.draw(tree)), settings);
        Hegel.test(tc -> assertEquals(0, tc.draw(tree.retryAfterFinish())), settings);
    }

    /** A tree: an {@code Integer} leaf or a {@code List} of trees. */
    private static Generator<Object> trees(int maxDepth, int maxLeaves) {
        return recursive(
                        integers().min(0).max(10).map(x -> (Object) x),
                        subtrees -> lists(subtrees).maxSize(3).map(xs -> (Object) xs))
                .maxDepth(maxDepth)
                .maxLeaves(maxLeaves);
    }

    private static int depth(Object tree) {
        if (tree instanceof List<?> children) {
            int deepest = 0;
            for (Object child : children) {
                deepest = Math.max(deepest, depth(child));
            }
            return deepest + 1;
        }
        return 0;
    }

    private static int leaves(Object tree) {
        if (tree instanceof List<?> children) {
            int total = 0;
            for (Object child : children) {
                total += leaves(child);
            }
            return total;
        }
        return 1;
    }

    @Test
    void valuesRespectTheDepthAndLeafLimits() {
        boolean[] sawBranch = {false};
        Hegel.test(
                tc -> {
                    Object tree = tc.draw(trees(3, 10));
                    assertTrue(depth(tree) <= 3, tree::toString);
                    assertTrue(leaves(tree) <= 10, tree::toString);
                    sawBranch[0] |= tree instanceof List<?>;
                },
                SETTINGS);
        assertTrue(sawBranch[0]);
    }

    @Test
    void depthZeroGeneratesOnlyLeaves() {
        Hegel.test(tc -> assertInstanceOf(Integer.class, tc.draw(trees(0, 10))), SETTINGS.testCases(50));
    }

    @Test
    void oversizedAttemptsAreRetried() {
        Generator<Object> bushy = recursive(
                        integers().min(0).max(10).map(x -> (Object) x),
                        subtrees -> lists(subtrees).minSize(3).map(xs -> (Object) xs))
                .maxLeaves(2);
        Hegel.test(tc -> assertInstanceOf(Integer.class, tc.draw(bushy)), SETTINGS.testCases(50));
    }

    @Test
    void invalidLimitsAreRejected() {
        assertThrows(IllegalArgumentException.class, () -> trees(-1, 10));
        assertThrows(IllegalArgumentException.class, () -> trees(3, 0));
    }

    @Test
    void recursiveTapeReplay() {
        Hegel.test(outer -> {
            int depth = outer.draw(integers().min(0).max(6));
            int limit = outer.draw(integers().min(1).max(32));
            var tree = trees(depth,limit);
            var first = outer.draw(tree);
            assertTrue(depth(first)<=depth);
            assertTrue(leaves(first)<=limit);
            var tape = new Tape(Tape.encode(outer.choices));
            var replay = new TestCase(null,tape);
            replay.draw(integers().min(0).max(6));
            replay.draw(integers().min(1).max(32));
            assertEquals(first,replay.draw(tree));
            tape.finish();
            assertEquals(outer.choices,replay.choices);
        }, SETTINGS.testCases(128));
    }

    @Test
    void retriesCannotLoopForever() {
        // Force a branch and two leaves in a one-leaf budget on every attempt.
        var prefix = new java.util.ArrayList<Object>();
        for (int i=0; i<9; i++) {
            prefix.add(true);
            prefix.add(false);
            prefix.add(false);
        }
        var tc = TestCase.shrinking(prefix);
        var tree = recursive(Generators.<Object>just(1),
            sub -> Generators.tuples(sub,sub).map(pair -> (Object)pair)).maxLeaves(1).maxDepth(2);
        assertThrows(AssumeRejected.class, () -> tc.draw(tree));
        assertEquals(27,tc.choices.size());
        assertTrue(tc.draws.isEmpty());
        assertTrue(tc.output.isEmpty());
    }

    @Test
    void forwardReference() {
        var ref = Generators.<Integer>deferred();
        var tc = new TestCase(null,null);
        assertThrows(IllegalStateException.class, () -> tc.draw(ref));
        ref.set(Generators.just(4));
        assertEquals(4,tc.draw(ref));
        assertThrows(IllegalStateException.class, () -> ref.set(Generators.just(3)));
        assertFalse(tc.draws.isEmpty());
    }
}
