package dev.hegel;

import java.util.*;
import java.math.BigInteger;
import java.util.function.Supplier;

public final class TestCase {
    sealed interface Node {}
    record IntegerChoice(BigInteger lo, BigInteger hi, BigInteger value) implements Node {}
    record Choice(double p, boolean value, boolean forced) implements Node {}
    record Span(long label, int start, int end, boolean discarded) {}
    private final Stream rng;
    private final Tape tape;
    final List<Node> choices = new ArrayList<>();
    final Map<String,Object> draws = new LinkedHashMap<>();
    final List<String> output = new ArrayList<>();
    private final Deque<Span> active = new ArrayDeque<>();
    final List<Span> spans = new ArrayList<>();

    TestCase(Stream rng, Tape tape) {
        this.rng = rng;
        this.tape = tape;
    }

    public long generateInteger(long min, long max) {
        return generateIntegerBig(BigInteger.valueOf(min), BigInteger.valueOf(max)).longValueExact();
    }

    public BigInteger generateIntegerBig(BigInteger min, BigInteger max) {
        if (min.compareTo(max)>0) throw new IllegalArgumentException("Invalid integer bounds");
        BigInteger x = tape != null ? tape.integer(min,max) :
            rng == null ? BigInteger.ZERO.max(min).min(max) : Integers.draw(rng,min,max);
        choices.add(new IntegerChoice(min,max,x));
        return x;
    }

    public boolean generateBoolean(double p) {
        if (!(p >= 0 && p <= 1)) throw new IllegalArgumentException("Invalid probability");
        boolean forced = p == 0 || p == 1;
        boolean value = tape != null ? tape.next(p) : forced ? p == 1 : rng != null && rng.coin(p);
        choices.add(new Choice(p, value, forced));
        return value;
    }

    public void assume(boolean condition) { if (!condition) reject(); }
    public void reject() { throw new AssumeRejected(); }
    public void note(String message) { output.add(message); }
    public void startSpan(long label) { active.push(new Span(label, choices.size(), 0, false)); }
    public void stopSpan(boolean discard) {
        Span span = active.pop();
        spans.add(new Span(span.label(), span.start(), choices.size(), discard));
    }
    public <T> T span(long label, Supplier<T> body) {
        startSpan(label);
        try { return body.get(); } finally { stopSpan(false); }
    }
    public <T> T drawSilent(Generator<T> g) {
        return span(g.label(), () -> g.doDraw(this));
    }
    public <T> T drawAndPrint(Generator<T> g, PrettyPrinter printer) {
        if (!(g instanceof PrintableGenerator<T> printable))
            throw new IllegalArgumentException("Expected a printable generator");
        return span(g.label(), () -> printable.doDrawAndPrint(this, printer));
    }
    public <T> T draw(Generator<T> g) { return draw(g, null); }
    public <T> T draw(Generator<T> g, String label) {
        if (label != null && label.contains("\n")) throw new IllegalArgumentException("Invalid draw label");
        var printer = new PrettyPrinter(true);
        T x = drawAndPrint(g, printer);
        String name = (label == null ? "draw" : label) + "_" + (draws.size()+1);
        draws.put(name, x);
        output.add("var " + name + " = " + printer + ";");
        return x;
    }
}
