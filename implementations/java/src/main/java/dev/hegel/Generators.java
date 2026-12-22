package dev.hegel;

import dev.hegel.generators.*;

public final class Generators {
    private Generators() {}
    public static <T> ListGenerator<T> lists(Generator<T> element) { return new ListGenerator<>(element,0,-1); }
    public static IntegerGenerator integers() { return new IntegerGenerator(Integer.MIN_VALUE, Integer.MAX_VALUE); }
    public static LongGenerator longs() { return new LongGenerator(Long.MIN_VALUE, Long.MAX_VALUE); }
    public static BigIntegerGenerator bigIntegers() { return new BigIntegerGenerator(null, null); }
    public static PrintableGenerator<Boolean> booleans() { return new BooleanGenerator(); }
    public static PrintableGenerator<Boolean> booleans(double p) { return weightedBooleans(p); }
    public static PrintableGenerator<Boolean> weightedBooleans(double p) { return new BooleanGenerator(p); }
}
