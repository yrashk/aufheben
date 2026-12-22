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
    private final Deque<Integer> active = new ArrayDeque<>();
    final List<Span> spans = new ArrayList<>();

    // A primitive choice can be copied independently of its generator,
    // e.g. the selector in a branch and the index in a sampled value.
    private static final long INT_SLOT = Label.of("primitive.integer");
    private static final long BOOL_SLOT = Label.of("primitive.boolean");

    private final List<Object> prefix;

    TestCase(Stream rng, Tape tape) { this(rng,tape,null); }

    static final class Overrun extends RuntimeException {}
    private boolean strict;

    static TestCase shrinking(List<Object> prefix) {
        var tc = new TestCase(null,null,prefix);
        tc.strict = true;
        return tc;
    }

    private Object proposed() {
        if (strict && choices.size()>=prefix.size()) throw new Overrun();
        return choices.size()<prefix.size() ? prefix.get(choices.size()) : null;
    }

    TestCase(Stream rng, Tape tape, List<Object> prefix) {
        this.prefix = prefix==null ? List.of() : prefix;
        this.rng = rng;
        this.tape = tape;
    }

    public long generateInteger(long min, long max) {
        return generateIntegerBig(BigInteger.valueOf(min), BigInteger.valueOf(max)).longValueExact();
    }

    public BigInteger generateIntegerBig(BigInteger min, BigInteger max) {
        if (min.compareTo(max)>0) throw new IllegalArgumentException("Invalid integer bounds");
        BigInteger x;
        if (proposed()!=null) {
            if (proposed() instanceof BigInteger n && n.compareTo(min)>=0 && n.compareTo(max)<=0)
                x = n;
            else {
                x = BigInteger.ZERO.max(min).min(max);
                if (x.compareTo(max)<0) x = x.add(BigInteger.ONE);
                else if (x.compareTo(min)>0) x = x.subtract(BigInteger.ONE);
            }
        } else x = tape != null ? tape.integer(min,max) :
            rng == null ? BigInteger.ZERO.max(min).min(max) : Integers.draw(rng,min,max);
        spans.add(new Span(INT_SLOT, choices.size(), choices.size()+1, false));
        choices.add(new IntegerChoice(min,max,x));
        return x;
    }

    public boolean generateBoolean(double p) {
        if (!(p >= 0 && p <= 1)) throw new IllegalArgumentException("Invalid probability");
        Object proposal = proposed();
        boolean forced = p == 0 || p == 1;
        boolean value = tape != null ? tape.next(p) : forced ? p == 1 :
            proposal!=null ? !Boolean.FALSE.equals(proposal) : rng != null && rng.coin(p);
        spans.add(new Span(BOOL_SLOT, choices.size(), choices.size()+1, false));
        choices.add(new Choice(p, value, forced));
        return value;
    }

    private final Map<Long,Recursion> recursions = new HashMap<>();
    private long recursionId;

    public long newRecursion(long maxDepth, long maxLeaves) {
        var state = new Recursion(this,maxDepth,maxLeaves);
        recursions.put(++recursionId,state);
        return recursionId;
    }

    public boolean recursionBranch(long id, long depth) { return recursions.get(id).branch(this,depth); }
    public boolean recursionLeaf(long id) { return recursions.get(id).leaf(); }
    public void recursionRetry(long id) { recursions.get(id).retry(); }
    public boolean recursionFinish(long id) { return recursions.get(id).finish(this); }
    public void recursionFree(long id) { recursions.remove(id); }

    // Recursive targets are uniform, unlike ordinary integer draws.
    long uniformTarget(long maximum) {
        BigInteger hi = BigInteger.valueOf(maximum);
        Object proposal = proposed();
        long value = 2;
        if (tape!=null) value = tape.integer(BigInteger.TWO,hi).longValueExact();
        else if (proposal!=null)
            value = proposal instanceof BigInteger n && n.compareTo(BigInteger.TWO)>=0 &&
                n.compareTo(hi)<=0 ? n.longValueExact() : Math.min(3,maximum);
        else if (rng!=null) {
            long size = maximum-1, word = rng.word(), low = word*size;
            value += Math.unsignedMultiplyHigh(word,size);
            if (Long.compareUnsigned(low,-size)>0 &&
                Long.compareUnsigned(low+Math.unsignedMultiplyHigh(rng.word(),size),low)<0) value++;
        }
        spans.add(new Span(INT_SLOT,choices.size(),choices.size()+1,false));
        choices.add(new IntegerChoice(BigInteger.TWO,hi,BigInteger.valueOf(value)));
        return value;
    }

    // The end-of-attempt decision is observable but consumes no random word.
    boolean retryDecision(boolean retry, boolean forced) {
        Object proposal = proposed();
        boolean again = tape!=null ? tape.next(forced ? 0 : .5) :
            !forced && (proposal!=null ? !Boolean.FALSE.equals(proposal) : rng!=null && retry);
        spans.add(new Span(BOOL_SLOT,choices.size(),choices.size()+1,false));
        choices.add(new Choice(.5,again,forced));
        return again;
    }

    private static final class CollectionState {
        final long min, max;
        final double probability;
        long count, rejected;
        boolean stop;
        CollectionState(long min, long max) {
            this.min = min;
            this.max = max;
            probability = 1 - 1/(2 + Math.min(Math.max(min,5),(max-min)/2.0));
        }
    }

    private final Map<Long,CollectionState> collections = new HashMap<>();
    private long collectionId;
    private CollectionState firstCollection;

    // The reducer needs the actual size limit. The probability alone
    // cannot distinguish larger limits once it reaches its plateau.
    long variableListLimit() {
        return collectionId==1 && firstCollection.min==0 && firstCollection.rejected==0
            ? firstCollection.max : 0;
    }

    public long newCollection(long min, long max) {
        if (max == -1) max = min<=100 ? 100 : Math.addExact(min,100);
        if (min<0 || max<min) throw new IllegalArgumentException("Invalid collection bounds");
        var state = new CollectionState(min,max);
        if (collectionId==0) firstCollection = state;
        collections.put(++collectionId,state);
        return collectionId;
    }

    public boolean collectionMore(long id) {
        var state = collections.get(id);
        boolean required = state.count < state.min;
        boolean forced = required || state.stop || state.count >= state.max;
        boolean more;
        if (state.min == state.max) more = required;
        else {
            // A forced stop still occupies a choice slot. An exhausted
            // shrink prefix interrupts before this flag can be recorded.
            Object proposal = proposed();
            double p = state.probability;
            if (tape!=null) more = tape.next(forced ? (required ? 1 : 0) : p);
            else if (forced) more = required;
            else if (proposal!=null) more = !Boolean.FALSE.equals(proposal);
            else {
                more = rng!=null && rng.continueList(p);
            }
            choices.add(new Choice(p,more,forced));
        }
        if (more) state.count++;
        return more;
    }

    public void collectionReject(long id, String why) {
        var state = collections.get(id);
        if (state.count==0) throw new IllegalStateException("No element to reject");
        state.count--;
        if (++state.rejected > Math.max(3,state.count*2)) {
            if (state.count < state.min) reject();
            state.stop = true;
        }
    }

    public void collectionFree(long id) { collections.remove(id); }

    public void assume(boolean condition) { if (!condition) reject(); }
    public void reject() { throw new AssumeRejected(); }
    public void note(String message) { output.add(message); }
    public void startSpan(long label) {
        // Group order follows the opening of each span, including parents.
        active.push(spans.size());
        spans.add(new Span(label,choices.size(),choices.size(),false));
    }
    public void stopSpan(boolean discard) {
        int index = active.pop();
        Span span = spans.get(index);
        spans.set(index,new Span(span.label(), span.start(), choices.size(), discard));
    }
    public <T> T span(long label, Supplier<T> body) {
        startSpan(label);
        try { return body.get(); } finally { stopSpan(false); }
    }
    public <T> T drawSilent(Generator<T> g) {
        return span(g.label(), () -> g.doDraw(this));
    }
    public static IllegalArgumentException unprintable(Generator<?> generator) {
        return new InvalidArgument(generator.getClass().getName()
                + " cannot print the values it draws: implement PrintableGenerator, or make it printable"
                + " with .printWith((value, printer) -> ...) or .printAsRepr(); a map whose input is"
                + " printable can print the call with .printAsCall(\"Type.factory\"); or draw it with"
                + " tc.drawSilent(...)");
    }

    public <T> T drawAndPrint(Generator<T> g, PrettyPrinter printer) {
        if (!(g instanceof PrintableGenerator<T> printable))
            throw unprintable(g);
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
