package dev.hegel;

import java.util.*;
import java.nio.ByteBuffer;
import java.math.BigInteger;
import java.util.function.Supplier;

public final class TestCase {
    sealed interface Node {}
    record Branch(TestCase child) implements Node {}
    record ChildValues(List<Object> values) {}
    private final int depth;
    record IntegerChoice(BigInteger lo, BigInteger hi, BigInteger value) implements Node {}
    record FloatChoice(int width, double low, double high, boolean nan, boolean infinity,
                       double minimum, long bits) implements Node {}
    record TextChoice(int min, int max, List<List<Integer>> intervals, String value) implements Node {}
    record ByteChoice(int min, int max, ByteBuffer data) implements Node {
        ByteChoice(int min, int max, byte[] bytes) {
            this(min,max,ByteBuffer.wrap(bytes.clone()).asReadOnlyBuffer());
        }
        byte[] value() {
            byte[] copy = new byte[data.remaining()];
            data.duplicate().get(copy);
            return copy;
        }
    }
    record Choice(double p, boolean value, boolean forced) implements Node {}
    record Span(long label, int start, int end, boolean discarded) {}
    private final Stream rng;
    private final Tape tape;
    final List<Node> choices = new ArrayList<>();
    final Map<String,Object> draws;
    final List<String> output;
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
        this(rng,tape,prefix,null);
    }

    private TestCase(Stream rng, Tape tape, List<Object> prefix, TestCase parent) {
        depth = parent == null ? 0 : parent.depth+1;
        draws = parent == null ? new LinkedHashMap<>() : parent.draws;
        output = parent == null ? new ArrayList<>() : parent.output;
        strict = parent != null && parent.strict;
        this.prefix = prefix==null ? List.of() : prefix;
        this.rng = rng;
        this.tape = tape;
    }

    /** Split off a child stream. Draws share the callback log in execution order. */
    public TestCase branch() {
        if (depth>=100) throw new InvalidArgument("Clone depth exceeds 100");
        var proposal = proposed();
        if (proposal!=null && !(proposal instanceof ChildValues)) throw new Overrun();
        var child = new TestCase(rng==null ? null : rng.branch(),
            tape==null ? null : tape.branch(depth),
            proposal instanceof ChildValues c ? c.values() : null,this);
        choices.add(new Branch(child));
        return child;
    }

    private boolean reduceBranches = true;
    public void disableBranchShrinking() { reduceBranches = false; }
    boolean reduceBranches() { return reduceBranches; }

    int countMaximum = -1;
    boolean sizedCount;

    /** Draw a count and that many elements. Generation is limited to 65.
     * Replay uses the count in the recording and accepts any nonnegative
     * int maximum. Shrinking assumes a count-only predicate. */
    public List<BigInteger> drawCounted(int maximum, boolean sized) {
        if (!choices.isEmpty() || maximum < 0)
            throw new InvalidArgument("Expected a single counted draw with a nonnegative maximum");
        if (tape == null && maximum > 65)
            throw new InvalidArgument("Counted generation requires a maximum of 0..65");
        countMaximum = maximum;
        sizedCount = sized;
        var source = Generators.bigIntegers().min(BigInteger.ZERO).max(BigInteger.valueOf(maximum));
        int n = draw(source).intValueExact();
        if (tape != null && n > tape.remainingChoices())
            throw new DidNotReproduceException("Missing counted elements");
        int limit = sized ? maximum / Math.max(1,n) : maximum;
        var element = Generators.bigIntegers().min(BigInteger.ZERO).max(BigInteger.valueOf(limit));
        // A recording may declare an enormous count before an invalid element.
        // Grow the result only as elements are successfully read.
        var xs = new ArrayList<BigInteger>();
        for (int i=0;i<n;i++) xs.add(draw(element));
        return xs;
    }

    public long generateInteger(long min, long max) {
        return generateIntegerBig(BigInteger.valueOf(min), BigInteger.valueOf(max)).longValueExact();
    }

    public BigInteger generateIntegerBig(BigInteger min, BigInteger max) {
        return integer(min,max,true);
    }

    private BigInteger integer(BigInteger min, BigInteger max, boolean span) {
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
        if (span) spans.add(new Span(INT_SLOT, choices.size(), choices.size()+1, false));
        choices.add(new IntegerChoice(min,max,x));
        return x;
    }

    public double generateFloat(int width, double low, double high, boolean nan, boolean infinity,
                                boolean excludeMin, boolean excludeMax, double minimum) {
        if (width!=32 && width!=64) throw new InvalidArgument("Invalid float width");
        if (excludeMin) low = width==32 ? Math.nextUp((float)low) : Math.nextUp(low);
        if (excludeMax) high = width==32 ? Math.nextDown((float)high) : Math.nextDown(high);
        if (Double.isNaN(low) || Double.isNaN(high) || Double.compare(low,high)>0)
            throw new InvalidArgument("Invalid float bounds");
        var sampler = new Floating(rng,width,low,high,nan,infinity,minimum);
        double x;
        Object proposal = proposed();
        if (tape!=null) {
            x = tape.floating();
            if (!sampler.valid(x)) throw new DidNotReproduceException("Incompatible float");
        } else if (proposal instanceof Long bits && sampler.valid(Double.longBitsToDouble(bits)))
            x = Double.longBitsToDouble(bits);
        else x = proposal!=null || rng==null ? sampler.simplest() : sampler.sample();
        choices.add(new FloatChoice(width,low,high,nan,infinity,minimum,Double.doubleToRawLongBits(x)));
        return sampler.result(x);
    }

    public byte[] generateBytes(long minimum, long maximum) {
        if (maximum==-1) maximum = minimum<=100 ? 100 : Math.addExact(minimum,100);
        if (minimum<0 || maximum<minimum || maximum>Integer.MAX_VALUE)
            throw new IllegalArgumentException("Invalid byte length");
        int min = (int)minimum, max = (int)maximum;
        byte[] bytes;
        Object proposal = proposed();
        if (proposal instanceof ByteBuffer b && b.remaining()>=min && b.remaining()<=max) {
            bytes = new byte[b.remaining()];
            b.duplicate().get(bytes);
        } else if (proposal!=null || (rng==null && tape==null)) bytes = new byte[min];
        else if (tape!=null) bytes = tape.bytes(min,max);
        else bytes = sampleBytes(min,max);
        choices.add(new ByteChoice(min,max,bytes));
        return bytes;
    }

    private byte[] sampleBytes(int min, int max) {
        // Special values are the shortest zero string, a single zero if
        // distinct and permitted, and a single 0xff if permitted.
        int pool = min>1 || max==0 ? 1 : min==1 ? 2 : 3;
        if (rng.unit()<.01*pool) {
            int i = rng.index(pool);
            if (i==0) return new byte[min];
            return new byte[]{i==pool-1 ? (byte)0xff : 0};
        }
        int size = sampleLength(min,max);
        byte[] bytes = new byte[size];
        for (int i=0; i<size; i++) bytes[i] = (byte)(rng.word()>>>32);
        return bytes;
    }

    private int sampleLength(int min, int max) {
        int size = min;
        if (min<max) {
            double u = rng.unit();
            double p = continuation(min,max);
            size += (int)Math.min(max-min,Math.log(u)/Math.log(p));
        }
        return size;
    }

    public String generateString(long minimum, long maximum, TextDomain domain) {
        if (maximum==-1) maximum = minimum<=100 ? 100 : Math.addExact(minimum,100);
        if (minimum<0 || maximum<minimum || maximum>Integer.MAX_VALUE)
            throw new IllegalArgumentException("Invalid string length");
        int min = (int)minimum, max = (int)maximum;
        if (domain.size==0) {
            if (max==0) return "";
            throw new InvalidArgument("No valid characters in the specified range");
        }
        Object proposal = proposed();
        String value;
        if (tape!=null) value = tape.text(min,max,domain);
        else if (proposal instanceof String str && domain.contains(str)
                && str.codePointCount(0,str.length())>=min && str.codePointCount(0,str.length())<=max)
            value = str;
        else if (proposal!=null || rng==null) value = Character.toString(domain.scalar(0)).repeat(min);
        else {
            var pool = domain.examples(min,max);
            if (rng.unit()<Math.min(.5,pool.size()*.01)) value = pool.get(rng.index(pool.size()));
            else {
                int[] subset = new int[1+rng.index(Math.min(10,domain.size))];
                for (int i=0; i<subset.length; i++) subset[i] = domain.sample(rng);
                int length = sampleLength(min,max);
                var result = new StringBuilder(length);
                for (int i=0; i<length; i++) result.appendCodePoint(subset[rng.index(subset.length)]);
                value = result.toString();
            }
        }
        choices.add(new TextChoice(min,max,domain.intervals,value));
        return value;
    }

    private static double continuation(long min, long max) {
        return 1 - 1/(2 + Math.min(Math.max(min,5),(max-min)/2.0));
    }

    private static final BigInteger U64 = BigInteger.ONE.shiftLeft(64).subtract(BigInteger.ONE);

    private BigInteger unsigned(BigInteger maximum) {
        return integer(BigInteger.ZERO,maximum,false);
    }

    public UUID generateUuid(Integer version) {
        if (version!=null && (version<1 || version>5)) throw new IllegalArgumentException("Invalid UUID version");
        long hi = unsigned(U64).longValue(), lo = unsigned(U64).longValue();
        if (version!=null) {
            hi = (hi & ~0xf000L) | ((long)version << 12);
            lo = (lo & 0x3fffffffffffffffL) | Long.MIN_VALUE;
        } else if (hi==0 && lo==0) lo = 1;
        return new UUID(hi,lo);
    }

    // Ordered special-purpose ranges from Hegel special.rs (LICENSE.hegel).
    private record Network(BigInteger base, BigInteger maximum) {
        Network(String hex, int hostBits) {
            this(new BigInteger(hex,16), BigInteger.ONE.shiftLeft(hostBits).subtract(BigInteger.ONE));
        }
    }

    private static final Network[] V4 = {
        new Network("00000000", 24), // 0.0.0.0/8
        new Network("0a000000", 24), // 10.0.0.0/8
        new Network("64400000", 22), // 100.64.0.0/10
        new Network("7f000000", 24), // 127.0.0.0/8
        new Network("a9fe0000", 16), // 169.254.0.0/16
        new Network("ac100000", 20), // 172.16.0.0/12
        new Network("c0000000", 8), // 192.0.0.0/24
        new Network("c0000000", 3), // 192.0.0.0/29
        new Network("c0000008", 0), // 192.0.0.8/32
        new Network("c0000009", 0), // 192.0.0.9/32
        new Network("c000000a", 0), // 192.0.0.10/32
        new Network("c00000aa", 0), // 192.0.0.170/32
        new Network("c00000ab", 0), // 192.0.0.171/32
        new Network("c0000200", 8), // 192.0.2.0/24
        new Network("c01fc400", 8), // 192.31.196.0/24
        new Network("c034c100", 8), // 192.52.193.0/24
        new Network("c0586300", 8), // 192.88.99.0/24
        new Network("c0a80000", 16), // 192.168.0.0/16
        new Network("c0af3000", 8), // 192.175.48.0/24
        new Network("c6120000", 17), // 198.18.0.0/15
        new Network("c6336400", 8), // 198.51.100.0/24
        new Network("cb007100", 8), // 203.0.113.0/24
        new Network("f0000000", 28), // 240.0.0.0/4
        new Network("ffffffff", 0), // 255.255.255.255/32
    };

    private static final Network[] V6 = {
        new Network("00000000000000000000000000000001", 0), // ::1/128
        new Network("00000000000000000000000000000000", 0), // ::/128
        new Network("00000000000000000000ffff00000000", 32), // ::ffff:0.0.0.0/96
        new Network("0064ff9b000000000000000000000000", 32), // 64:ff9b::/96
        new Network("0064ff9b000100000000000000000000", 80), // 64:ff9b:1::/48
        new Network("01000000000000000000000000000000", 64), // 100::/64
        new Network("20010000000000000000000000000000", 105), // 2001::/23
        new Network("20010000000000000000000000000000", 96), // 2001::/32
        new Network("20010001000000000000000000000001", 0), // 2001:1::1/128
        new Network("20010001000000000000000000000002", 0), // 2001:1::2/128
        new Network("20010002000000000000000000000000", 80), // 2001:2::/48
        new Network("20010003000000000000000000000000", 96), // 2001:3::/32
        new Network("20010004011200000000000000000000", 80), // 2001:4:112::/48
        new Network("20010010000000000000000000000000", 100), // 2001:10::/28
        new Network("20010020000000000000000000000000", 100), // 2001:20::/28
        new Network("20010db8000000000000000000000000", 96), // 2001:db8::/32
        new Network("20020000000000000000000000000000", 112), // 2002::/16
        new Network("2620004f800000000000000000000000", 80), // 2620:4f:8000::/48
        new Network("fc000000000000000000000000000000", 121), // fc00::/7
        new Network("fe800000000000000000000000000000", 118), // fe80::/10
    };

    private byte[] special(Network[] ranges, int size) {
        Network n = ranges[unsigned(BigInteger.valueOf(ranges.length-1)).intValueExact()];
        byte[] bytes = n.base.add(unsigned(n.maximum)).toByteArray();
        byte[] result = new byte[size];
        int count = Math.min(size,bytes.length);
        System.arraycopy(bytes,bytes.length-count,result,size-count,count);
        return result;
    }

    public byte[] generateIpv4() {
        if (unsigned(BigInteger.ONE).signum()!=0) return special(V4,4);
        byte[] result = new byte[4];
        for (int i=0; i<4; i++) result[i] = unsigned(BigInteger.valueOf(255)).byteValue();
        return result;
    }

    public byte[] generateIpv6() {
        if (unsigned(BigInteger.ONE).signum()!=0) return special(V6,16);
        return java.nio.ByteBuffer.allocate(16).putLong(unsigned(U64).longValue())
            .putLong(unsigned(U64).longValue()).array();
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

    void forcedTreeStop(double probability) {
        if (tape!=null) tape.forcedSlot();
        spans.add(new Span(BOOL_SLOT,choices.size(),choices.size()+1,false));
        choices.add(new Choice(probability,false,true));
    }

    // The end-of-attempt decision is observable but consumes no random word.
    boolean retryDecision(boolean retry, boolean forced) {
        Object proposal = proposed();
        if (forced) {
            forcedTreeStop(.5);
            return false;
        }
        boolean again = tape!=null ? tape.next(.5) :
            proposal!=null ? !Boolean.FALSE.equals(proposal) : rng!=null && retry;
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
            probability = continuation(min,max);
        }
    }

    private final Map<Long,CollectionState> collections = new HashMap<>();
    private long collectionId;
    private CollectionState firstCollection;

    // The reducer needs the actual size limit. The probability alone
    // cannot distinguish larger limits once it reaches its plateau.
    int variableListMinimum() { return Math.toIntExact(firstCollection.min); }
    long variableListLimit() {
        return collectionId==1 &&
            (firstCollection.min==2 || firstCollection.min<firstCollection.max) && firstCollection.rejected==0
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
            if (forced) {
                if (tape!=null) tape.forcedSlot();
                more = required;
            } else if (tape!=null) more = tape.next(p);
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
