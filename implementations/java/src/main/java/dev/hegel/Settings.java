package dev.hegel;

import java.util.List;
import java.util.Set;

public final class Settings {
    final long testCases;
    final Long seed;
    final List<String> blobs;
    final Set<HealthCheck> suppressed;

    public Settings() { this(100, null, List.of(), Set.of()); }
    private Settings(long n, Long seed, List<String> blobs, Set<HealthCheck> suppressed) {
        if (n <= 0) throw new IllegalArgumentException("testCases must be positive");
        this.testCases = n;
        this.seed = seed;
        this.blobs = blobs;
        this.suppressed = suppressed;
    }
    public Settings seed(long seed) { return new Settings(testCases, seed, blobs, suppressed); }
    public Settings noSeed() { return new Settings(testCases, null, blobs, suppressed); }
    public Settings testCases(long n) { return new Settings(n, seed, blobs, suppressed); }
    public Settings reproduceFailure(String... values) {
        return new Settings(testCases, seed, List.of(values), suppressed);
    }
    public Settings suppressHealthCheck(HealthCheck... checks) {
        return new Settings(testCases, seed, blobs, Set.of(checks));
    }
}
