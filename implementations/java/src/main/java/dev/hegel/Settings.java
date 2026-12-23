package dev.hegel;

import java.util.List;
import java.util.Set;

public final class Settings {
    final boolean shrink;
    final long testCases;
    final Long seed;
    final List<String> blobs;
    final Set<HealthCheck> suppressed;

    public Settings() { this(100, null, List.of(), Set.of(), true); }
    private Settings(long n, Long seed, List<String> blobs, Set<HealthCheck> suppressed, boolean shrink) {
        if (n <= 0) throw new IllegalArgumentException("testCases must be positive");
        this.shrink = shrink;
        this.testCases = n;
        this.seed = seed;
        this.blobs = blobs;
        this.suppressed = suppressed;
    }
    /** Disable reduction to retain the first failing example, including all its readings. */
    public Settings shrink(boolean enabled) { return new Settings(testCases, seed, blobs, suppressed, enabled); }
    public Settings seed(long seed) { return new Settings(testCases, seed, blobs, suppressed, shrink); }
    public Settings noSeed() { return new Settings(testCases, null, blobs, suppressed, shrink); }
    public Settings testCases(long n) { return new Settings(n, seed, blobs, suppressed, shrink); }
    public Settings reproduceFailure(String... values) {
        return new Settings(testCases, seed, List.of(values), suppressed, shrink);
    }
    public Settings suppressHealthCheck(HealthCheck... checks) {
        return new Settings(testCases, seed, blobs, Set.of(checks), shrink);
    }
}
