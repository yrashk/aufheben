import com.google.gson.*;
import dev.hegel.*;
import java.io.*;
import java.math.BigInteger;
import java.util.*;
import static dev.hegel.Generators.*;

public final class Baseline {
    static final Gson JSON = new Gson();
    static class Counterexample extends RuntimeException {}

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
