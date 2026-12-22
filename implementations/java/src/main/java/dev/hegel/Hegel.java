package dev.hegel;

import java.util.List;
import java.util.HashSet;
import java.util.concurrent.ThreadLocalRandom;
import java.util.function.Consumer;

public final class Hegel {
    private Hegel() {}
    public static RunReport test(Consumer<TestCase> body) { return test(body, new Settings()); }
    public static RunReport test(Consumer<TestCase> body, Settings settings) {
        RunReport report = run(body, settings);
        report.throwIfFailed();
        return report;
    }
    public static RunReport run(Consumer<TestCase> body) { return run(body, new Settings()); }
    public static RunReport run(Consumer<TestCase> body, Settings settings) {
        if (!settings.blobs.isEmpty()) {
            for (String blob : settings.blobs) {
                Tape tape = new Tape(blob);
                var tc = new TestCase(null, tape);
                try {
                    body.accept(tc);
                } catch (AssumeRejected ignored) {
                    continue;
                } catch (HegelException e) {
                    throw e;
                } catch (RuntimeException | AssertionError failure) {
                    tape.finish();
                    return failed(tc, failure, 0, 0, blob);
                }
            }
            throw new DidNotReproduceException("Stored failures no longer reproduce");
        }
        long seed = settings.seed == null ? ThreadLocalRandom.current().nextLong() : settings.seed;
        var root = new Stream(seed);
        long valid = 0, invalid = 0;
        var seen = new HashSet<List<Object>>();
        Mutations mutations = null;
        while (valid < settings.testCases) {
            boolean first = valid + invalid == 0 && settings.testCases > 1;
            var prefix = mutations==null ? null : mutations.next(root,seen);
            var tc = new TestCase(first ? null : root.spawn(), null, prefix);
            try {
                body.accept(tc);
                valid++;
                var values = Mutations.values(tc);
                seen.add(values);
                if (valid>=10 && prefix==null) mutations = new Mutations(tc,values);
            } catch (AssumeRejected ignored) {
                seen.add(Mutations.values(tc));
                invalid++;
                if (invalid >= 50 && valid < 10 && !settings.suppressed.contains(HealthCheck.FILTER_TOO_MUCH))
                    return new RunReport(RunStatus.ERROR, new RunStatistics(valid,invalid,0,0),
                        "Too many rejected cases", RunErrorKind.HEALTH_CHECK, HealthCheck.FILTER_TOO_MUCH, List.of());
                if (invalid > 458 + 100*valid) break;
            } catch (HegelException e) {
                throw e;
            } catch (RuntimeException | AssertionError failure) {
                return failed(tc, failure, valid, invalid, Tape.encode(tc.choices));
            }
            if (tc.choices.isEmpty()) break;
        }
        var stats = new RunStatistics(valid,invalid,0,0);
        if (valid == 0) return new RunReport(RunStatus.ERROR, stats, "No valid cases",
                                             RunErrorKind.UNSATISFIABLE, null, List.of());
        return new RunReport(RunStatus.PASSED, stats, List.of());
    }

    private static RunReport failed(TestCase tc, Throwable error, long valid, long invalid, String blob) {
        var failure = new Failure(error.getClass().getName(), blob, null,
                                  error, tc.draws, tc.output, null);
        return new RunReport(RunStatus.FAILED, new RunStatistics(valid,invalid,0,1), List.of(failure));
    }
}
