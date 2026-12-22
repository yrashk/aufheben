package dev.hegel;

import static dev.hegel.Generators.uuids;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

class UuidGeneratorTest {
    private static void assertAllExamples(Generator<UUID> gen, java.util.function.Predicate<UUID> test) {
        Hegel.test(tc -> {
            UUID value = tc.drawSilent(gen);
            org.junit.jupiter.api.Assertions.assertNotEquals(new UUID(0,0),value);
            org.junit.jupiter.api.Assertions.assertTrue(test.test(value));
        }, new Settings().seed(42).testCases(128));
    }

    private static void findAny(Generator<UUID> gen, java.util.function.Predicate<UUID> test) {
        var seen = new java.util.concurrent.atomic.AtomicBoolean();
        Hegel.test(tc -> { if (test.test(tc.drawSilent(gen))) seen.set(true); },
            new Settings().seed(42).testCases(128));
        org.junit.jupiter.api.Assertions.assertTrue(seen.get());
    }

    @Test
    void defaultGeneratesValidUuids() {
        assertAllExamples(uuids(), u -> UUID.fromString(u.toString()).equals(u));
    }

    /** By default the version is unconstrained, so the engine emits non-RFC versions too. */
    @Test
    void defaultIsNotPinnedToAnRfcVersion() {
        findAny(uuids(), u -> u.version() < 1 || u.version() > 5);
    }

    @ParameterizedTest
    @ValueSource(ints = {1, 2, 3, 4, 5})
    void configuredUuidVersionsAreRespected(int version) {
        assertAllExamples(
                uuids().version(version), u -> UUID.fromString(u.toString()).equals(u) && u.version() == version && u.variant() == 2);
    }

    @ParameterizedTest
    @ValueSource(ints = {0, 6, 7, 8, 9})
    void invalidVersionsAreRejected(int version) {
        assertThrows(IllegalArgumentException.class, () -> uuids().version(version));
    }
}
