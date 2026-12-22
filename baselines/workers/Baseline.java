import com.google.gson.*;
import dev.hegel.*;
import java.io.*;
import java.math.BigInteger;
import java.util.*;
import static dev.hegel.Generators.*;

public final class Baseline {
    static final Gson JSON = new Gson();
    static class Counterexample extends RuntimeException {}

    static Object literal(JsonElement x) {
        if (x.getAsJsonPrimitive().isString()) return x.getAsString();
        if (x.getAsJsonPrimitive().isBoolean()) return x.getAsBoolean();
        return x.getAsBigInteger();
    }

    static List<Object> population(JsonObject p) {
        return p.getAsJsonArray("values").asList().stream().map(Baseline::literal).toList();
    }

    @SuppressWarnings("unchecked")
    static Generator<?> tree(JsonObject p, Generator<?> leaf) {
        return recursive((Generator<Object>)leaf,
            child -> new dev.hegel.generators.TupleGenerator<>(List.of(child,child),parts -> parts))
            .maxDepth(p.get("depth").getAsInt()).maxLeaves(p.get("leaves").getAsInt());
    }

    // F48 control. At depth one a binary tree cannot exhaust three leaves.
    static Generator<?> retryProbe(boolean extraRetry) {
        Generator<Object> probe = tc -> {
            long id = tc.newRecursion(1, 3);
            try {
                while (true) {
                    Object tree = subtree(tc, id, 0);
                    if (tc.recursionFinish(id)) return tree;
                    if (extraRetry) tc.recursionRetry(id);
                }
            } finally {
                tc.recursionFree(id);
            }
        };
        return probe.printAsRepr();
    }

    static Object subtree(TestCase tc, long id, long depth) {
        if (tc.recursionBranch(id, depth))
            return List.of(subtree(tc,id,depth+1), subtree(tc,id,depth+1));
        if (!tc.recursionLeaf(id)) throw new AssertionError("unexpected leaf exhaustion");
        return tc.drawSilent(bigIntegers().min(BigInteger.ZERO).max(BigInteger.ONE));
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

    static Generator<?> generator(JsonObject p) {
        var kind = p.get("kind").getAsString();
        int min = p.has("minimum") ? p.get("minimum").getAsInt() : 0;
        int max = p.has("maximum") ? p.get("maximum").getAsInt() : 0;
        var ints = p.has("lo") && !kind.equals("float") ? bigIntegers().min(p.get("lo").getAsBigInteger())
            .max(p.get("hi").getAsBigInteger()) : null;
        return switch (kind) {
            case "retry-probe" -> retryProbe(p.get("extra").getAsBoolean());
            case "text" -> {
                var strings = text().minSize(min).maxSize(max);
                yield p.has("alphabet") ? strings.alphabet(p.get("alphabet").getAsString()) : strings;
            }
            case "binary" -> binary().minSize(min).maxSize(max);
            case "float" -> {
                if (p.get("width").getAsInt()==32) {
                    var g = Generators.floats();
                    if (p.has("lo")) g = g.min(p.get("lo").getAsFloat());
                    if (p.has("hi")) g = g.max(p.get("hi").getAsFloat());
                    yield g;
                }
                var g = Generators.doubles();
                if (p.has("lo")) g = g.min(p.get("lo").getAsDouble());
                if (p.has("hi")) g = g.max(p.get("hi").getAsDouble());
                yield g;
            }
            case "ipv4" -> Generators.ipAddresses().v4();
            case "ipv6" -> p.get("mixed").getAsBoolean() ? Generators.ipAddresses() : Generators.ipAddresses().v6();
            case "uuid" -> p.get("version").getAsInt()==0 ? Generators.uuids() :
                Generators.uuids().version(p.get("version").getAsInt());
            case "tree" -> tree(p,ints);
            case "integer" -> ints;
            case "boolean" -> booleans();
            case "affine" -> ints.map(v -> v.multiply(p.get("scale").getAsBigInteger())
                .add(p.get("offset").getAsBigInteger()));
            case "constant" -> just(literal(p.get("value")));
            case "sample" -> sampledFrom(population(p));
            case "sequence" -> lists(generator(p.getAsJsonObject("element"))).minSize(min).maxSize(max);
            case "tuple", "branch" -> {
                var parts = p.getAsJsonArray("parts").asList().stream()
                    .map(x -> generator(x.getAsJsonObject())).toArray(Generator<?>[]::new);
                yield kind.equals("tuple") ? tuples(parts) : oneOf(parts);
            }
            case "filter" -> ints.filter(x -> x.mod(p.get("divisor").getAsBigInteger()).signum()!=0);
            case "flatmap" -> ints.flatMap(n -> lists(booleans()).minSize(n.intValueExact())
                .maxSize(n.intValueExact()).map(flags -> List.of(n,flags)));
            case "permutation" -> permutations(population(p));
            case "subsequence" -> subsequences(population(p)).minSize(min).maxSize(max);
            case "dict" -> maps(sampledFrom(population(p)),booleans()).minSize(min).maxSize(max);
            case "unique" -> lists(ints).minSize(min).maxSize(max).unique();
            case "set" -> sets(ints).minSize(min).maxSize(max);
            default -> throw new IllegalArgumentException(kind);
        };
    }

    static Map<String, Object> check(JsonObject request) {
        var p = request.getAsJsonObject("program");
        var settings = new Settings().testCases(request.get("budget").getAsLong())
            .seed(request.get("seed").getAsBigInteger().longValue())
            .database(Database.disabled()).derandomize(false)
            .phases(Phase.GENERATE, Phase.SHRINK).verbosity(Verbosity.QUIET)
            .reportMultipleFailures(false);
        if (request.has("blob")) settings = settings.reproduceFailure(request.get("blob").getAsString());
        if (p.has("suppress_filter") && p.get("suppress_filter").getAsBoolean())
            settings = settings.suppressHealthCheck(HealthCheck.FILTER_TOO_MUCH);
        var trace = new ArrayList<Map<String,Object>>();
        String status = "pass";
        try {
            Hegel.test(tc -> {
                var event = new HashMap<String,Object>();
                trace.add(event);
                event.put("verdict", "interrupted");
                event.put("draws", List.of());
                var kind = p.get("kind").getAsString();
                if (kind.equals("boolean") || kind.equals("weighted")) {
                    event.put("draws", List.of(tc.draw(kind.equals("boolean")
                        ? booleans() : booleans(p.get("p").getAsDouble()))));
                    event.put("verdict", "pass");
                    return;
                }
                if (!List.of("list","dependent","integer","affine").contains(kind)) {
                    Object value;
                    if (kind.equals("float") && p.has("primitive")) {
                        int width = p.get("width").getAsInt();
                        value = tc.generateFloat(width,Double.NEGATIVE_INFINITY,Double.POSITIVE_INFINITY,
                            true,true,false,false,width==32 ? Float.MIN_VALUE : Double.MIN_VALUE);
                    } else value = tc.draw(generator(p));
                    if (kind.equals("uuid") || kind.equals("ipv6")) value = specialValue(value);
                    if (value instanceof Float || value instanceof Double)
                        value = List.of("f64", HexFormat.of().toHexDigits(Double.doubleToRawLongBits(((Number)value).doubleValue())));
                    if (value instanceof byte[] bytes) value = List.of("bytes", Base64.getEncoder().encodeToString(bytes));
                    if (value instanceof Set<?> xs)
                        value = List.of("set",xs.stream().map(BigInteger.class::cast).sorted().toList());
                    event.put("draws",List.of(value));
                    if (kind.equals("float") && request.has("blob")) {
                        event.put("verdict","fail");
                        throw new Counterexample();
                    }
                    event.put("verdict","pass");
                    return;
                }
                var ints = bigIntegers().min(p.get("lo").getAsBigInteger()).max(p.get("hi").getAsBigInteger());
                BigInteger x;
                switch (kind) {
                    case "list" -> {
                        var list = tc.draw(lists(ints).minSize(p.get("minimum").getAsInt())
                                                       .maxSize(p.get("maximum").getAsInt()));
                        event.put("draws", List.of(list));
                        x = list.stream().reduce(BigInteger.ZERO, BigInteger::add);
                    }
                    case "dependent" -> {
                        var a = tc.draw(ints);
                        var b = tc.draw(ints);
                        var c = tc.draw(bigIntegers().min(a.min(b)).max(a.max(b)));
                        event.put("draws", List.of(a,b,c));
                        x = a;
                    }
                    case "integer", "affine" -> {
                        x = tc.draw(kind.equals("integer") ? ints : ints.map(v ->
                            v.multiply(p.get("scale").getAsBigInteger()).add(p.get("offset").getAsBigInteger())));
                        event.put("draws", List.of(x));
                    }
                    default -> throw new IllegalArgumentException(kind);
                }
                if ((p.has("even_only") && p.get("even_only").getAsBoolean() && x.testBit(0)) ||
                    (p.has("multiple_of") && x.remainder(p.get("multiple_of").getAsBigInteger()).signum() != 0)) {
                    event.put("verdict", "reject");
                    tc.assume(false);
                }
                if (p.has("fail_at") && x.compareTo(p.get("fail_at").getAsBigInteger()) >= 0 &&
                    (!p.has("fail_through") || x.compareTo(p.get("fail_through").getAsBigInteger()) <= 0)) {
                    event.put("verdict", "fail");
                    throw new Counterexample();
                }
                event.put("verdict", "pass");
            }, settings, Reporter.silent());
        } catch (Counterexample e) {
            status = "fail";
        } catch (HealthCheckFailure e) {
            if (e.healthCheck().orElseThrow() != HealthCheck.FILTER_TOO_MUCH) throw e;
            status = "health_check";
        } catch (UnsatisfiableException e) {
            status = "unsatisfiable";
        }
        return Map.of("trace", trace, "status", status);
    }

    public static void main(String[] args) throws IOException {
        System.out.println(JSON.toJson(Map.of("runtime", Runtime.version().toString(),
            "core", Hegel.engineVersion(), "backend", "JNA")));
        var input = new BufferedReader(new InputStreamReader(System.in));
        for (String line; (line = input.readLine()) != null;) {
            try {
                System.out.println(JSON.toJson(check(JsonParser.parseString(line).getAsJsonObject())));
            } catch (RuntimeException e) {
                System.out.println(JSON.toJson(Map.of("error", e.toString())));
            }
        }
    }
}
