package dev.hegel;

import com.google.gson.*;
import java.io.*;
import java.math.BigInteger;
import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;

/** Standalone corpus checker and JSON-lines worker. No JSON library in the engine. */
public final class Check {
    private static final Gson JSON = new GsonBuilder().serializeNulls().create();

    private static BigInteger number(JsonElement encoded) {
        if (encoded.isJsonArray()) {
            JsonArray pair = encoded.getAsJsonArray();
            if (pair.size()!=2 || !pair.get(0).getAsString().equals("integer"))
                throw new IllegalArgumentException("Expected integer tag");
            return new BigInteger(pair.get(1).getAsString());
        }
        return new BigInteger(encoded.getAsString());
    }

    private static long seed(JsonElement encoded) {
        BigInteger n = number(encoded);
        if (n.signum()<0 || n.bitLength()>64) throw new IllegalArgumentException("Invalid seed");
        return n.longValue();
    }

    private static Object wire(BigInteger n) {
        return n.abs().bitLength()>63 ? List.of("integer",n.toString()) : n.longValueExact();
    }

    private static Generator<BigInteger> integers(JsonObject p) {
        var g = Generators.bigIntegers().min(number(p.get("lo"))).max(number(p.get("hi")));
        if (p.get("kind").getAsString().equals("affine"))
            return g.map(x -> x.multiply(number(p.get("scale"))).add(number(p.get("offset")))).printAsRepr();
        return g;
    }

    private static Generator<List<BigInteger>> list(JsonObject p) {
        return Generators.lists(integers(p)).minSize(p.get("minimum").getAsInt())
            .maxSize(p.get("maximum").getAsInt());
    }

    private static boolean shrinkableStreams(JsonObject p) {
        var steps = p.getAsJsonArray("steps");
        int depth = 0;
        while (depth<steps.size() && steps.get(depth).getAsJsonArray().get(0).getAsString().equals("clone"))
            depth++;
        int draws = steps.size()-depth;
        if (depth==0 || draws<1 || draws>2) return false;
        for (int i=depth;i<steps.size();i++)
            if (!steps.get(i).getAsJsonArray().get(0).getAsString().equals("int")) return false;
        int a = steps.get(depth).getAsJsonArray().get(1).getAsInt();
        int b = steps.get(steps.size()-1).getAsJsonArray().get(1).getAsInt();
        if (depth==2 && steps.get(1).getAsJsonArray().get(1).getAsInt()==0)
            return a==1 && b==2 || a==2 && b==1;
        for (int i=0;i<depth;i++)
            if (steps.get(i).getAsJsonArray().get(1).getAsInt()!=i) return false;
        return a==depth && b==depth;
    }

    // A window between consecutive multiples can never enter the shrinker.
    private static boolean filteredWindow(JsonObject p) {
        if (!p.has("multiple_of") || !p.has("fail_through")) return false;
        var divisor = number(p.get("multiple_of"));
        var low = number(p.get("fail_at"));
        var high = number(p.get("fail_through"));
        return divisor.signum()>0 && low.compareTo(high)<=0 &&
            high.subtract(high.mod(divisor)).compareTo(low)<0;
    }

    private static boolean supported(JsonObject p) {
        return switch (p.get("kind").getAsString()) {
            case "streams" -> !p.has("shrink") || !p.get("shrink").getAsBoolean() || shrinkableStreams(p);
            case "text" -> p.has("minimum") && p.has("maximum") && p.size()==(p.has("alphabet") ? 4 : 3);
            case "characters" -> p.size()==6 && p.has("codec") && p.has("min_codepoint") &&
                p.has("max_codepoint") && p.has("include_characters") && p.has("exclude_characters");
            case "binary" -> p.size()==3 && p.has("minimum") && p.has("maximum");
            case "ipv4" -> p.size()==1 || (p.size()==3 && p.has("base") && p.has("prefix"));
            case "ipv6" -> p.size()==2 && p.has("mixed");
            case "uuid" -> p.size()==3 && p.has("allow_nil") && p.has("version");
            case "tree", "java-tree" -> p.size()==5 && p.has("leaves") && p.has("depth") && p.has("lo") && p.has("hi");
            case "set", "unique" -> p.size()==5 && p.has("lo") && p.has("hi") &&
                p.has("minimum") && p.has("maximum");
            case "permutation" -> p.size()==2 && p.has("values");
            case "subsequence", "dict", "java-map" -> p.size()==4 && p.has("values") &&
                p.has("minimum") && p.has("maximum");
            case "tuple", "branch" -> p.size()==2 && p.has("parts");
            case "sequence" -> p.size()==4 && p.has("element") && p.has("minimum") && p.has("maximum");
            case "sample" -> p.size()==2 && p.has("values");
            case "constant" -> p.size()==2 && p.has("value");
            case "counted-sum" -> p.has("shrink") && p.get("shrink").isJsonPrimitive() &&
                p.getAsJsonPrimitive("shrink").isBoolean() && p.has("fail_at") && number(p.get("lo")).signum()==0 &&
                (p.get("shrink").getAsBoolean()
                    ? number(p.get("fail_at")).signum()==0 && number(p.get("hi")).signum()>=0 &&
                      number(p.get("hi")).intValueExact()<=65 ||
                      number(p.get("fail_at")).equals(BigInteger.ONE) && number(p.get("hi")).signum()>0 &&
                      number(p.get("hi")).intValueExact()<=10 &&
                      (!p.has("multiple_of") || number(p.get("multiple_of")).equals(BigInteger.ONE)) &&
                      (!p.has("even_only") || !p.get("even_only").getAsBoolean())
                    : number(p.get("hi")).signum()>=0 && number(p.get("hi")).intValueExact()<=65);
            case "counted" -> number(p.get("lo")).signum()==0 && number(p.get("hi")).intValueExact()<=65;
            case "list" -> p.has("minimum") && p.has("maximum") && p.has("lo") && p.has("hi") &&
                (Set.of("kind","minimum","maximum","lo","hi","multiple_of","even_only","suppress_filter")
                    .containsAll(p.keySet()) || p.has("fail_at") &&
                 Set.of("kind","minimum","maximum","lo","hi","multiple_of","even_only","suppress_filter",
                        "fail_at","fail_through").containsAll(p.keySet()) &&
                 (filteredWindow(p) ||
                  p.get("minimum").getAsInt()==2 && p.get("maximum").getAsInt()==2 &&
                  BranchPairShrink.signedListBounds(number(p.get("lo")),number(p.get("hi"))) ||
                  p.get("minimum").getAsInt()==1 && p.get("maximum").getAsInt()==1 ||
                  (p.get("minimum").getAsInt()<p.get("maximum").getAsInt() ||
                   p.get("minimum").getAsInt()==2 && p.get("maximum").getAsInt()==2) &&
                  number(p.get("lo")).signum()==0 && number(p.get("fail_at")).signum()>0));
            case "filter" -> p.has("lo") && p.has("hi") && p.has("divisor") &&
                (p.size()==4 || p.size()==5 && p.has("suppress_filter"));
            case "flatmap" -> p.size()==3 && p.has("lo") && p.has("hi");
            case "dependent" -> p.has("lo") && p.has("hi") &&
                Set.of("kind","lo","hi","multiple_of","even_only","suppress_filter").containsAll(p.keySet());
            case "integer", "affine" -> p.has("lo") && p.has("hi") &&
                Set.of("kind","lo","hi","scale","offset","even_only","multiple_of","fail_at",
                       "fail_through","suppress_filter").containsAll(p.keySet());
            case "boolean" -> p.size()==1;
            case "float" -> p.has("width") && (p.get("width").getAsInt()==32 || p.get("width").getAsInt()==64)
                && (!p.has("lo_open") || p.has("lo") && p.getAsJsonPrimitive("lo_open").isBoolean())
                && (!p.has("hi_open") || p.has("hi") && p.getAsJsonPrimitive("hi_open").isBoolean())
                && Set.of("kind","width","lo","hi","lo_open","hi_open").containsAll(p.keySet());
            case "weighted" -> p.size()==2 && p.has("p");
            default -> false;
        };
    }

    private static Object floating(double value) {
        long bits = Double.doubleToRawLongBits(value);
        return Double.isFinite(value) && bits!=Long.MIN_VALUE ? value :
            List.of("float",wire(new BigInteger(Long.toUnsignedString(bits))));
    }

    private static Object portableDraw(Object value, TestCase tc) {
        // F50/F53: the portable callback keeps the raw NaN payload at both
        // widths, even when the Java API returns a nested Float.
        var floats = tc.choices.stream().filter(TestCase.FloatChoice.class::isInstance)
            .map(TestCase.FloatChoice.class::cast).iterator();
        return encoded(value,floats);
    }

    private static Object encoded(Object draw) {
        return encoded(draw,Collections.emptyIterator());
    }

    private static Object encoded(Object draw, Iterator<TestCase.FloatChoice> floats) {
        if (draw instanceof Float || draw instanceof Double) {
            double x = ((Number)draw).doubleValue();
            long bits = Double.doubleToRawLongBits(x);
            if (floats.hasNext()) {
                var choice = floats.next();
                if (Double.isNaN(x)) bits = choice.bits();
            }
            return List.of("f64",HexFormat.of().toHexDigits(bits));
        }
        if (draw instanceof byte[] bytes) return List.of("bytes",Base64.getEncoder().encodeToString(bytes));
        if (draw instanceof BigInteger x) return wire(x);
        if (draw instanceof Set<?> xs)
            return List.of("set",xs.stream().map(BigInteger.class::cast).sorted().map(Check::wire).toList());
        if (draw instanceof List<?> xs) return xs.stream().map(x -> encoded(x,floats)).toList();
        return draw;
    }

    private static void predicate(JsonObject p, TestCase tc, BigInteger x, AssertionError failure) {
        if (p.has("even_only") && p.get("even_only").getAsBoolean()) tc.assume(!x.testBit(0));
        if (p.has("multiple_of")) tc.assume(x.mod(number(p.get("multiple_of"))).signum()==0);
        if (p.has("fail_at") && x.compareTo(number(p.get("fail_at")))>=0 &&
            (!p.has("fail_through") || x.compareTo(number(p.get("fail_through")))<=0))
            throw failure;
    }

    private static Object literal(JsonElement x) {
        if (x.isJsonPrimitive() && x.getAsJsonPrimitive().isString()) return x.getAsString();
        if (x.isJsonPrimitive() && x.getAsJsonPrimitive().isBoolean()) return x.getAsBoolean();
        return number(x);
    }

    private static List<Object> population(JsonObject p) {
        return p.getAsJsonArray("values").asList().stream().map(Check::literal).toList();
    }

    // The portable dict generator samples keys without replacement and
    // interleaves index and value choices. Java maps() retries duplicates.
    private static Generator<?> dictionary(JsonObject p) {
        var keys = population(p);
        var values = Generators.booleans();
        Generator<Map<String,Boolean>> draw = tc -> {
            var available = new ArrayList<>(keys);
            var result = new LinkedHashMap<String,Boolean>();
            long id = tc.newCollection(p.get("minimum").getAsLong(),p.get("maximum").getAsLong());
            try {
                while (!available.isEmpty() && tc.collectionMore(id)) {
                    int index = (int)tc.generateInteger(0,available.size()-1);
                    result.put((String)available.remove(index),tc.drawSilent(values));
                }
                return result;
            } finally {
                tc.collectionFree(id);
            }
        };
        return draw.printAsRepr();
    }

    // Widen the producer without introducing a map span around each leaf.
    @SuppressWarnings("unchecked")
    private static Generator<Object> tree(JsonObject p) {
        var leaves = (Generator<Object>)(Generator<?>)integers(p);
        var generator = Generators.recursive(leaves, child ->
            new dev.hegel.generators.TupleGenerator<>(List.of(child,child),parts -> parts))
            .maxDepth(p.get("depth").getAsInt()).maxLeaves(p.get("leaves").getAsInt());
        return p.get("kind").getAsString().equals("tree") ? generator.retryAfterFinish() : generator;
    }

    // Expand RFC 5952 text directly. InetAddress could collapse mapped IPv6 to IPv4.
    private static Object specialValue(Object value) {
        if (value instanceof UUID uuid) return uuid.toString().replace("-", "");
        if (!(value instanceof String ip) || !ip.contains(":")) return value;
        String[] halves = ip.split("::",-1);
        StringBuilder hex = new StringBuilder();
        for (int i=0; i<halves.length; i++) {
            if (i==1) {
                int right = halves[i].isEmpty() ? 0 : halves[i].split(":").length;
                hex.append("0".repeat(32-hex.length()-4*right));
            }
            if (!halves[i].isEmpty())
                for (String part : halves[i].split(":")) hex.append("0".repeat(4-part.length())).append(part);
        }
        return hex.toString();
    }

    private static Generator<?> compile(JsonObject p) {
        return switch (p.get("kind").getAsString()) {
            case "boolean" -> Generators.booleans();
            case "float" -> {
                boolean openMin = p.has("lo_open") && p.get("lo_open").getAsBoolean();
                boolean openMax = p.has("hi_open") && p.get("hi_open").getAsBoolean();
                if (p.get("width").getAsInt()==32) {
                    var g = Generators.floats();
                    if (openMin) g = g.minValueExclusive(p.get("lo").getAsFloat());
                    else if (p.has("lo")) g = g.min(p.get("lo").getAsFloat());
                    if (openMax) g = g.maxValueExclusive(p.get("hi").getAsFloat());
                    else if (p.has("hi")) g = g.max(p.get("hi").getAsFloat());
                    yield g;
                }
                var g = Generators.doubles();
                if (openMin) g = g.minValueExclusive(p.get("lo").getAsDouble());
                else if (p.has("lo")) g = g.min(p.get("lo").getAsDouble());
                if (openMax) g = g.maxValueExclusive(p.get("hi").getAsDouble());
                else if (p.has("hi")) g = g.max(p.get("hi").getAsDouble());
                yield g;
            }
            case "weighted" -> Generators.weightedBooleans(p.get("p").getAsDouble());
            case "list" -> list(p);
            case "text" -> {
                int min = p.get("minimum").getAsInt(), max = p.get("maximum").getAsInt();
                var strings = Generators.text().minSize(min).maxSize(max);
                if (!p.has("alphabet")) yield strings;
                String alphabet = p.get("alphabet").getAsString();
                // Python allows empty alphabets whenever the minimum is zero (F04).
                yield alphabet.isEmpty() && min==0 ? Generators.just("") : strings.alphabet(alphabet);
            }
            case "characters" -> Generators.characters().codec(p.get("codec").getAsString())
                .codepoints(p.get("min_codepoint").getAsInt(),p.get("max_codepoint").getAsInt())
                .includeCharacters(p.get("include_characters").getAsString())
                .excludeCharacters(p.get("exclude_characters").getAsString());
            case "binary" -> Generators.binary().minSize(p.get("minimum").getAsInt())
                .maxSize(p.get("maximum").getAsInt());
            case "ipv4" -> {
                if (!p.has("base")) yield Generators.ipAddresses().v4();
                long base = p.get("base").getAsLong();
                int prefix = p.get("prefix").getAsInt();
                if (prefix<0 || prefix>32 || base<0 || base>0xffffffffL ||
                    (base & ((1L<<(32-prefix))-1))!=0) throw new IllegalArgumentException("Invalid network");
                Generator<String> network = tc -> {
                    long x = tc.generateInteger(base,base+(1L<<(32-prefix))-1);
                    return (x>>>24)+"."+((x>>>16)&255)+"."+((x>>>8)&255)+"."+(x&255);
                };
                yield network.printAsRepr();
            }
            case "ipv6" -> p.get("mixed").getAsBoolean() ? Generators.ipAddresses() : Generators.ipAddresses().v6();
            case "uuid" -> {
                int version = p.get("version").getAsInt();
                if (!p.get("allow_nil").getAsBoolean())
                    yield version==0 ? Generators.uuids() : Generators.uuids().version(version);
                if (version!=0) throw new IllegalArgumentException("Nil conflicts with version");
                Generator<UUID> nullable = tc -> tc.generateBoolean(.1) ? new UUID(0,0) : tc.generateUuid(null);
                yield nullable.printAsRepr();
            }
            case "tree", "java-tree" -> tree(p);
            case "unique" -> Generators.lists(integers(p)).minSize(p.get("minimum").getAsInt())
                .maxSize(p.get("maximum").getAsInt()).unique();
            case "set" -> Generators.sets(integers(p)).minSize(p.get("minimum").getAsInt())
                .maxSize(p.get("maximum").getAsInt());
            case "permutation" -> Generators.permutations(population(p));
            case "subsequence" -> Generators.subsequences(population(p))
                .minSize(p.get("minimum").getAsInt()).maxSize(p.get("maximum").getAsInt());
            case "dict" -> dictionary(p);
            case "java-map" -> Generators.maps(Generators.sampledFrom(population(p)),Generators.booleans())
                .minSize(p.get("minimum").getAsInt()).maxSize(p.get("maximum").getAsInt());
            case "filter" -> integers(p).filter(x -> x.mod(number(p.get("divisor"))).signum()!=0);
            case "flatmap" -> integers(p).flatMap(n -> Generators.lists(Generators.booleans())
                .minSize(n.intValueExact()).maxSize(n.intValueExact())
                .map(flags -> List.of(n,flags)).printAsRepr());
            case "integer", "affine", "dependent" -> integers(p);
            case "sequence" -> Generators.lists(compile(p.getAsJsonObject("element")))
                .minSize(p.get("minimum").getAsInt()).maxSize(p.get("maximum").getAsInt());
            case "tuple", "branch" -> {
                var parts = p.getAsJsonArray("parts").asList().stream()
                    .map(x -> compile(x.getAsJsonObject())).toArray(Generator<?>[]::new);
                yield p.get("kind").getAsString().equals("tuple")
                    ? Generators.tuples(parts) : Generators.oneOf(parts);
            }
            case "constant" -> Generators.just(literal(p.get("value")));
            case "sample" -> Generators.sampledFrom(population(p));
            default -> throw new IllegalArgumentException("Unsupported generator");
        };
    }

    private static BigInteger streams(TestCase root, JsonObject p) {
        if (!p.has("shrink") || !p.get("shrink").getAsBoolean()) root.disableBranchShrinking();
        var cases = new ArrayList<TestCase>();
        cases.add(root);
        var sum = BigInteger.ZERO;
        for (var element : p.getAsJsonArray("steps")) {
            var step = element.getAsJsonArray();
            var tc = cases.get(step.get(1).getAsInt());
            switch (step.get(0).getAsString()) {
                case "clone" -> cases.add(tc.branch());
                case "boolean" -> {
                    if (tc.draw(Generators.booleans())) sum = sum.add(BigInteger.ONE);
                }
                case "int" -> sum = sum.add(tc.draw(step.size()==2 ? integers(p) :
                    Generators.bigIntegers().min(number(step.get(2))).max(number(step.get(3)))));
                default -> throw new IllegalArgumentException("Invalid stream step");
            }
        }
        return sum;
    }

    // The portable observation API uses the reference generator and primitive
    // label IDs. Java's local span labels are specific to the Java frontend.
    private static List<List<Object>> childSpans(TestCase tc) {
        var spans = new ArrayList<List<Object>>();
        for (var span : tc.spans) {
            boolean integer = span.label()==Label.of("hegel.integers");
            if (!integer && span.label()!=Label.of("hegel.booleans")) continue;
            // Even an interrupted draw opens both reference spans, with
            // start == end when the child tape has already run out.
            spans.add(List.of(integer ? "12151622342271564127" : "11831254163728645249",
                span.start(),span.end(),span.discarded()));
            spans.add(List.of(integer ? "4292566895643532246" : "14264759746430117512",
                span.start(),span.end(),span.discarded()));
        }
        return spans;
    }

    private static JsonArray choiceNodes(TestCase tc) {
        var nodes = new JsonArray();
        for (var node : tc.choices) {
            switch (node) {
                case TestCase.Branch n -> nodes.add(JSON.toJsonTree(Map.of(
                    "type","clone","constraints",Map.of("spans",childSpans(n.child())),
                    "value",choiceNodes(n.child()),"was_forced",false)));
                case TestCase.TextChoice n -> nodes.add(JSON.toJsonTree(Map.of(
                    "type", "string", "constraints", Map.of("min_size",n.min(),"max_size",n.max(),
                        "intervals",n.intervals()), "value",n.value(), "was_forced",false)));
                case TestCase.ByteChoice n -> nodes.add(JSON.toJsonTree(Map.of(
                    "type", "bytes", "constraints", Map.of("min_size",n.min(),"max_size",n.max()),
                    "value", encoded(n.value()), "was_forced", false)));
                case TestCase.FloatChoice n -> nodes.add(JSON.toJsonTree(Map.of(
                    "type", "float", "constraints", Map.of("min_value", floating(n.low()),
                        "max_value", floating(n.high()), "allow_nan", n.nan(), "allow_infinity", n.infinity(),
                        "smallest_nonzero_magnitude", n.minimum()),
                    "value", floating(Double.longBitsToDouble(n.bits())), "was_forced", false)));
                case TestCase.Choice n -> nodes.add(JSON.toJsonTree(Map.of(
                    "type", "boolean", "constraints", Map.of("p", n.p()),
                    "value", n.value(), "was_forced", n.forced())));
                case TestCase.IntegerChoice n -> nodes.add(JSON.toJsonTree(Map.of(
                    "type", "integer", "constraints", Map.of("min_value", wire(n.lo()),
                        "max_value", wire(n.hi()), "weights", JsonNull.INSTANCE, "shrink_towards", 0),
                    "value", wire(n.value()), "was_forced", false)));
            }
        }
        return nodes;
    }

    private static BigInteger drawCounted(TestCase tc, JsonObject p) {
        var readings = tc.drawCounted(number(p.get("hi")).intValueExact(),
            p.has("sized") && p.get("sized").getAsBoolean());
        return p.get("kind").getAsString().equals("counted-sum")
            ? readings.stream().reduce(BigInteger.ZERO, BigInteger::add)
            : BigInteger.valueOf(readings.size());
    }

    private static BigInteger dependent(TestCase tc, JsonObject p) {
        var source = integers(p);
        BigInteger a = tc.draw(source), b = tc.draw(source);
        return tc.draw(Generators.bigIntegers().min(a.min(b)).max(a.max(b)));
    }

    static JsonObject replayProgram(JsonObject p, String blob) {
        return replayProgram(p,blob,false);
    }

    private static double compareProduct(Object value, JsonElement bound) {
        if (value instanceof List<?> items) {
            var limits = bound.getAsJsonArray();
            for (int i=0; i<Math.min(items.size(), limits.size()); ++i) {
                double diff = compareProduct(items.get(i), limits.get(i));
                if (diff!=0) return diff;
            }
            return Integer.compare(items.size(), limits.size());
        }
        boolean floating = value instanceof Float || value instanceof Double;
        double x = floating ? ((Number)value).doubleValue() : 0;
        if (floating && !Double.isFinite(x)) return x;
        // Construct exact decimal values from the callback and binary64 bounds.
        BigDecimal left = floating ? new BigDecimal(x) : new BigDecimal(
            value instanceof Boolean bit ? BigInteger.valueOf(bit ? 1 : 0) : (BigInteger)value);
        if (bound.isJsonPrimitive() && bound.getAsJsonPrimitive().isNumber()
                && bound.getAsString().matches(".*[.eE].*"))
            return left.compareTo(new BigDecimal(bound.getAsDouble()));
        BigInteger y = bound.isJsonPrimitive() && bound.getAsJsonPrimitive().isBoolean()
            ? BigInteger.valueOf(bound.getAsBoolean() ? 1 : 0) : number(bound);
        return left.compareTo(new BigDecimal(y));
    }

    static JsonObject replayProgram(JsonObject p, String blob, boolean observeRejection) {
        boolean list = p.get("kind").getAsString().equals("list");
        boolean scalar = Set.of("integer", "affine").contains(p.get("kind").getAsString());
        boolean counted = Set.of("counted", "counted-sum").contains(p.get("kind").getAsString());
        boolean interval = p.get("kind").getAsString().equals("dependent");
        if (counted && (number(p.get("lo")).signum()!=0 ||
                number(p.get("hi")).intValueExact()<0 || !p.has("fail_at")))
            throw new IllegalArgumentException("Missing counted predicate or invalid bounds");
        boolean branches = p.get("kind").getAsString().equals("streams");
        boolean multi = branches || counted || interval;
        if (!multi && !list && !scalar && !Set.of("tuple", "tree", "ipv4", "ipv6", "uuid", "binary", "text", "characters", "float").contains(p.get("kind").getAsString()))
            throw new IllegalArgumentException("Unsupported replay");
        var generator = multi ? null : compile(p);
        var output = new JsonObject();
        var failure = new AssertionError("program replay");
        try {
            var report = Hegel.run(tc -> {
                var draw = branches ? streams(tc,p) : counted ? drawCounted(tc,p)
                    : interval ? dependent(tc,p) : tc.draw(generator);
                var draws = multi ? tc.draws.values().stream().map(Check::encoded).toList()
                    : List.of(list || scalar ? encoded(draw) :
                        Set.of("ipv6", "uuid").contains(p.get("kind").getAsString())
                            ? specialValue(draw) : portableDraw(draw,tc));
                output.add("event",JSON.toJsonTree(Map.of("draws",draws,
                    "choice_nodes",choiceNodes(tc),"verdict","fail","phase","final")));
                output.addProperty("blob",Tape.encode(tc.choices));
                if (p.get("kind").getAsString().equals("float") && p.has("fail_at")) {
                    double x = ((Number)draw).doubleValue();
                    if (p.get("fail_at").getAsDouble() <= x &&
                        (!p.has("fail_through") || x <= p.get("fail_through").getAsDouble()))
                        throw failure;
                    output.getAsJsonObject("event").addProperty("verdict","pass");
                    return;
                }
                if (p.get("kind").getAsString().equals("tuple") && p.has("fail_at") &&
                    (!(compareProduct(draw,p.get("fail_at"))>=0) ||
                     p.has("fail_through") && !(compareProduct(draw,p.get("fail_through"))<=0))) {
                    output.getAsJsonObject("event").addProperty("verdict","pass");
                    return;
                }
                if (multi || scalar || list) {
                    BigInteger value = multi || scalar ? (BigInteger)draw : ((List<?>)draw).stream()
                        .map(BigInteger.class::cast).reduce(BigInteger.ZERO,BigInteger::add);
                    try {
                        predicate(p,tc,value,failure);
                    } catch (AssumeRejected rejected) {
                        if (observeRejection)
                            output.getAsJsonObject("event").addProperty("verdict","reject");
                        throw rejected;
                    }
                    if (p.has("fail_at"))
                        output.getAsJsonObject("event").addProperty("verdict","pass");
                    return;
                }
                throw failure;
            },new Settings().reproduceFailure(blob));
            if (report.status()!=RunStatus.FAILED || !output.has("blob") ||
                    report.failures().size()!=1 || report.failures().get(0).exception()!=failure)
                throw new IllegalArgumentException("Program replay failed");
        } catch (DidNotReproduceException e) {
            if (!output.has("event")) throw e;
            String verdict = output.getAsJsonObject("event").get("verdict").getAsString();
            if (!verdict.equals("pass") && !(observeRejection && verdict.equals("reject"))) throw e;
            new Tape(blob).finish();
        }
        return output;
    }

    static JsonObject run(JsonObject p, long seed, long budget) {
        if (!supported(p)) throw new IllegalArgumentException("Unsupported program");
        boolean byTotal = p.get("kind").getAsString().equals("counted-sum");
        boolean keepFirst = byTotal && !p.get("shrink").getAsBoolean();
        boolean counted = byTotal || p.get("kind").getAsString().equals("counted");
        boolean branches = p.get("kind").getAsString().equals("streams");
        Generator<?> gen = branches || counted ? null : compile(p);
        var trace = new JsonArray();
        var failure = new AssertionError("counterexample");
        var settings = new Settings().seed(seed).testCases(budget).shrink(!keepFirst);
        if (p.has("suppress_filter") && p.get("suppress_filter").getAsBoolean())
            settings = settings.suppressHealthCheck(HealthCheck.FILTER_TOO_MUCH);
        var report = Hegel.run(tc -> {
            if (branches) {
                predicate(p,tc,streams(tc,p),failure);
                return;
            }
            if (counted) {
                predicate(p,tc,drawCounted(tc,p),failure);
                return;
            }
            if (p.get("kind").getAsString().equals("dependent")) {
                predicate(p,tc,dependent(tc,p),failure);
                return;
            }
            Object value = tc.draw(gen);
            if (value instanceof BigInteger x) predicate(p,tc,x,failure);
            if (value instanceof List<?> xs && (p.has("fail_at") ||
                    p.get("kind").getAsString().equals("list") && (p.has("multiple_of") || p.has("even_only"))))
                predicate(p,tc,xs.stream().map(BigInteger.class::cast)
                    .reduce(BigInteger.ZERO,BigInteger::add),failure);
        },settings,(tc,phase,outcome,accepted) -> {
            var nodes = choiceNodes(tc);
            String verdict = switch (outcome) {
                case VALID -> "pass";
                case INVALID -> tc.draws.isEmpty() ? "interrupted" : "reject";
                case INTERESTING -> "fail";
                case OVERRUN -> "interrupted";
            };
            String kind = p.get("kind").getAsString();
            boolean special = List.of("uuid","ipv6").contains(kind);
            boolean portable = kind.equals("float") || kind.equals("tuple");
            var event = JSON.toJsonTree(Map.of("draws",tc.draws.values().stream()
                .map(x -> portable ? portableDraw(x,tc) :
                    special ? specialValue(x) : encoded(x)).toList(),
                "choice_nodes",phase.equals("unreported") ? JsonNull.INSTANCE : nodes,
                "verdict",verdict,"phase",phase)).getAsJsonObject();
            if (byTotal && !keepFirst && number(p.get("fail_at")).equals(BigInteger.ONE) &&
                phase.equals("generate") && verdict.equals("fail") &&
                event.getAsJsonArray("draws").get(1).getAsInt()==0)
                throw new IllegalArgumentException("Unsupported first reading");
            if (phase.equals("shrink")) event.addProperty("accepted",accepted);
            trace.add(event);
        });
        var result = new JsonObject();
        switch (report.status()) {
            case PASSED -> result.addProperty("status","pass");
            case FAILED -> {
                var found = report.failures().getFirst();
                try { report.throwIfFailed(); } catch (AssertionError e) { if (e!=failure) throw e; }
                result.addProperty("status","fail");
                result.addProperty("blob",found.reproduceBlob().orElseThrow());
                result.add("draws",JSON.toJsonTree(found.draws().values().stream().map(Check::encoded).toList()));
            }
            case ERROR -> {
                if (report.healthCheckFailed()) {
                    result.addProperty("status","health_check");
                    result.addProperty("check","filter_too_much");
                } else if (report.errorKind().orElseThrow()==RunErrorKind.UNSATISFIABLE)
                    result.addProperty("status","unsatisfiable");
                else report.throwIfFailed();
            }
        }
        return JSON.toJsonTree(Map.of("trace",trace,"result",result)).getAsJsonObject();
    }

    static boolean same(JsonElement a, JsonElement b) {
        if (a.isJsonObject() && b.isJsonObject()) {
            var x = a.getAsJsonObject();
            var y = b.getAsJsonObject();
            return x.keySet().equals(y.keySet()) && x.keySet().stream().allMatch(k -> same(x.get(k),y.get(k)));
        }
        if (a.isJsonArray() && b.isJsonArray()) {
            var x = a.getAsJsonArray();
            var y = b.getAsJsonArray();
            if (x.size()!=y.size()) return false;
            for (int i=0;i<x.size();i++) if (!same(x.get(i),y.get(i))) return false;
            return true;
        }
        if (a.isJsonPrimitive() && a.getAsJsonPrimitive().isNumber())
            return b.isJsonPrimitive() && b.getAsJsonPrimitive().isNumber()
                && (a.getAsBigDecimal().scale()>0 && b.getAsBigDecimal().scale()>0
                    ? Double.compare(a.getAsDouble(),b.getAsDouble())==0
                    : a.getAsBigDecimal().compareTo(b.getAsBigDecimal())==0);
        return a.equals(b);
    }

    private static void replay(JsonObject p, JsonObject result) {
        var failure = new AssertionError("counterexample");
        var report = Hegel.run(tc -> {
            BigInteger x = p.get("kind").getAsString().equals("list")
                ? tc.draw(list(p)).stream().reduce(BigInteger.ZERO,BigInteger::add)
                : tc.draw(integers(p));
            predicate(p,tc,x,failure);
        },new Settings().reproduceFailure(result.get("blob").getAsString()));
        var found = report.failures().getFirst();
        var draw = found.draws().get("draw_1");
        if (!same(JSON.toJsonTree(List.of(encoded(draw))),result.get("draws")))
            throw new AssertionError("Replay value mismatch");
        try { report.throwIfFailed(); } catch (AssertionError e) {
            if (e==failure) return;
            throw e;
        }
        throw new AssertionError("Expected failure");
    }

    private static void verify(Path root) throws IOException {
        int runs=0, calls=0, skipped=0, replays=0;
        try (var paths = Files.walk(root)) {
            for (Path file : paths.filter(x -> x.toString().endsWith(".json")).toList()) {
                JsonObject corpus = JsonParser.parseString(Files.readString(file)).getAsJsonObject();
                long budget = corpus.getAsJsonObject("settings").get("test_cases").getAsLong();
                for (JsonElement entry : corpus.getAsJsonArray("runs")) {
                    var request = entry.getAsJsonObject();
                    var program = request.getAsJsonObject("program");
                    var result = request.getAsJsonObject("result");
                    if (result.get("status").getAsString().equals("fail")) {
                        replay(program,result);
                        replays++;
                    }
                    if (!supported(program)) { skipped++; continue; }
                    JsonObject response = run(program, seed(request.get("seed")),
                            request.has("budget") ? request.get("budget").getAsLong() : budget);
                    if (!same(response.get("trace"),request.get("trace")) ||
                        !same(response.get("result"),request.get("result")))
                        throw new AssertionError(file + " seed " + request.get("seed") + " " + program);
                    calls += response.getAsJsonArray("trace").size();
                    runs++;
                }
            }
        }
        if (runs==0) throw new AssertionError("No supported fixtures");
        if (skipped!=0) throw new AssertionError("Unsupported fixture count: "+skipped);
        System.out.printf("%d runs, %d callbacks, %d skipped, %d replays%n",runs,calls,skipped,replays);
    }

    public static void main(String[] args) throws IOException {
        if (args.length == 1) { verify(Path.of(args[0])); return; }
        var in = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8));
        for (String line; (line=in.readLine()) != null;) {
            try {
                var req = JsonParser.parseString(line).getAsJsonObject();
                var p = req.getAsJsonObject("program");
                String op = req.has("op") ? req.get("op").getAsString() : "run";
                System.out.println(switch (op) {
                    case "run" -> run(p,seed(req.get("seed")),req.get("budget").getAsLong());
                    case "replay" -> replayProgram(p,req.get("blob").getAsString(),
                        new JsonPrimitive(true).equals(req.get("observe_rejection")));
                    default -> throw new IllegalArgumentException("Unknown operation");
                });
            } catch (RuntimeException e) {
                System.out.println(JSON.toJson(Map.of("error", e.toString())));
            }
        }
    }
}
