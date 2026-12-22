package dev.hegel;

import dev.hegel.generators.BooleanGenerator;

public final class Generators {
    private Generators() {}
    public static PrintableGenerator<Boolean> booleans() { return new BooleanGenerator(); }
    public static PrintableGenerator<Boolean> booleans(double p) { return weightedBooleans(p); }
    public static PrintableGenerator<Boolean> weightedBooleans(double p) { return new BooleanGenerator(p); }
}
