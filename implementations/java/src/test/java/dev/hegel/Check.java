package dev.hegel;

import com.google.gson.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;

/** Standalone corpus checker and JSON-lines worker. No JSON library in the engine. */
public final class Check {
    private static final Gson JSON = new Gson();

    private static long seed(JsonElement encoded) {
        if (encoded.isJsonArray()) {
            JsonArray pair = encoded.getAsJsonArray();
            if (pair.size()!=2 || !pair.get(0).getAsString().equals("integer"))
                throw new IllegalArgumentException("Expected integer tag");
            return Long.parseUnsignedLong(pair.get(1).getAsString());
        }
        return Long.parseUnsignedLong(encoded.getAsString());
    }

    private static boolean supported(JsonObject p) {
        return switch (p.get("kind").getAsString()) {
            case "boolean" -> p.size()==1;
            case "weighted" -> p.size()==2 && p.has("p");
            default -> false;
        };
    }

    private static JsonObject run(JsonObject p, long seed, long budget) {
        if (!supported(p)) throw new IllegalArgumentException("Unsupported program");
        var gen = p.has("p") ? Generators.weightedBooleans(p.get("p").getAsDouble()) : Generators.booleans();
        var trace = new JsonArray();
        Hegel.test(tc -> {
            boolean value = tc.draw(gen);
            var nodes = new JsonArray();
            for (var n : tc.choices) {
                nodes.add(JSON.toJsonTree(Map.of("type", "boolean", "constraints", Map.of("p", n.p()),
                                                 "value", n.value(), "was_forced", n.forced())));
            }
            trace.add(JSON.toJsonTree(Map.of("draws", List.of(value), "choice_nodes", nodes,
                                             "verdict", "pass", "phase", "generate")));
        }, new Settings().seed(seed).testCases(budget));
        return JSON.toJsonTree(Map.of("trace", trace, "result", Map.of("status", "pass"))).getAsJsonObject();
    }

    private static void verify(Path root) throws IOException {
        int runs=0, calls=0, skipped=0;
        try (var paths = Files.walk(root)) {
            for (Path file : paths.filter(x -> x.toString().endsWith(".json")).toList()) {
                JsonObject corpus = JsonParser.parseString(Files.readString(file)).getAsJsonObject();
                long budget = corpus.getAsJsonObject("settings").get("test_cases").getAsLong();
                for (JsonElement entry : corpus.getAsJsonArray("runs")) {
                    var request = entry.getAsJsonObject();
                    var program = request.getAsJsonObject("program");
                    if (!supported(program)) { skipped++; continue; }
                    JsonObject response = run(program, seed(request.get("seed")),
                            request.has("budget") ? request.get("budget").getAsLong() : budget);
                    if (!response.get("trace").equals(request.get("trace")) ||
                        !response.get("result").equals(request.get("result")))
                        throw new AssertionError(file + " seed " + request.get("seed") + " " + program);
                    calls += response.getAsJsonArray("trace").size();
                    runs++;
                }
            }
        }
        if (runs==0) throw new AssertionError("No supported fixtures");
        System.out.printf("%d runs, %d callbacks, %d skipped%n",runs,calls,skipped);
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
