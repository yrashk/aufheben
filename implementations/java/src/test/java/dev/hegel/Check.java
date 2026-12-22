package dev.hegel;

import com.google.gson.*;
import java.io.*;
import java.math.BigInteger;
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

    private static boolean supported(JsonObject p) {
        return switch (p.get("kind").getAsString()) {
            case "list" -> p.size()==5 && p.has("minimum") && p.has("maximum") && p.has("lo") && p.has("hi");
            case "integer" -> p.size()==3 && p.has("lo") && p.has("hi");
            case "boolean" -> p.size()==1;
            case "weighted" -> p.size()==2 && p.has("p");
            default -> false;
        };
    }

    private static JsonObject run(JsonObject p, long seed, long budget) {
        if (!supported(p)) throw new IllegalArgumentException("Unsupported program");
        Generator<?> gen = p.has("minimum") ? list(p) : p.has("lo") ? integers(p) : p.has("p") ? Generators.weightedBooleans(p.get("p").getAsDouble()) : Generators.booleans();
        var trace = new JsonArray();
        Hegel.test(tc -> {
            Object value = tc.draw(gen);
            if (value instanceof BigInteger x) value = wire(x);
            else if (value instanceof List<?> xs) value = xs.stream().map(x -> wire((BigInteger)x)).toList();
            var nodes = new JsonArray();
            for (var node : tc.choices) {
                switch (node) {
                    case TestCase.Choice n -> nodes.add(JSON.toJsonTree(Map.of(
                        "type", "boolean", "constraints", Map.of("p", n.p()),
                        "value", n.value(), "was_forced", n.forced())));
                    case TestCase.IntegerChoice n -> nodes.add(JSON.toJsonTree(Map.of(
                        "type", "integer", "constraints", Map.of("min_value", wire(n.lo()),
                            "max_value", wire(n.hi()), "weights", JsonNull.INSTANCE, "shrink_towards", 0),
                        "value", wire(n.value()), "was_forced", false)));
                }
            }
            trace.add(JSON.toJsonTree(Map.of("draws", List.of(value), "choice_nodes", nodes,
                                             "verdict", "pass", "phase", "generate")));
        }, new Settings().seed(seed).testCases(budget));
        return JSON.toJsonTree(Map.of("trace", trace, "result", Map.of("status", "pass"))).getAsJsonObject();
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
                && a.getAsBigDecimal().compareTo(b.getAsBigDecimal())==0;
        return a.equals(b);
    }

    private static void replay(JsonObject p, JsonObject result) {
        var failure = new AssertionError("counterexample");
        var report = Hegel.run(tc -> {
            BigInteger x = p.get("kind").getAsString().equals("list")
                ? tc.draw(list(p)).stream().reduce(BigInteger.ZERO,BigInteger::add)
                : tc.draw(integers(p));
            if (p.has("even_only") && p.get("even_only").getAsBoolean()) tc.assume(!x.testBit(0));
            if (p.has("multiple_of")) tc.assume(x.mod(number(p.get("multiple_of"))).signum()==0);
            if (x.compareTo(number(p.get("fail_at")))>=0 &&
                (!p.has("fail_through") || x.compareTo(number(p.get("fail_through")))<=0))
                throw failure;
        },new Settings().reproduceFailure(result.get("blob").getAsString()));
        var found = report.failures().getFirst();
        var draw = found.draws().get("draw_1");
        Object encoded = draw instanceof List<?> xs
            ? xs.stream().map(x -> wire((BigInteger)x)).toList() : wire((BigInteger)draw);
        if (!same(JSON.toJsonTree(List.of(encoded)),result.get("draws")))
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
        System.out.printf("%d runs, %d callbacks, %d skipped, %d replays%n",runs,calls,skipped,replays);
    }

    public static void main(String[] args) throws IOException {
        if (args.length == 1) { verify(Path.of(args[0])); return; }
        var in = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8));
        for (String line; (line=in.readLine()) != null;) {
            try {
                var req = JsonParser.parseString(line).getAsJsonObject();
                System.out.println(run(req.getAsJsonObject("program"),seed(req.get("seed")),req.get("budget").getAsLong()));
            } catch (RuntimeException e) {
                System.out.println(JSON.toJson(Map.of("error", e.toString())));
            }
        }
    }
}
