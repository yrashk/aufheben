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
        return run(body,settings,(tc,phase,outcome,accepted) -> {});
    }

    interface Observer {
        void record(TestCase tc, String phase, CaseOutcome outcome, boolean accepted);
    }

    static RunReport run(Consumer<TestCase> body, Settings settings, Observer observer) {
        if (!settings.blobs.isEmpty()) {
            for (String blob : settings.blobs) {
                Tape tape = new Tape(blob);
                var tc = new TestCase(null, tape);
                try {
                    body.accept(tc);
                } catch (AssumeRejected ignored) {
                    continue;
                } catch (HegelException | InvalidArgument e) {
                    throw e;
                } catch (RuntimeException | AssertionError failure) {
                    tape.finish();
                    return failed(tc, failure, new RunStatistics(0,0,0,1), blob);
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
                observer.record(tc,"generate",CaseOutcome.VALID,false);
                valid++;
                var values = Mutations.values(tc);
                seen.add(values);
                if (valid>=10 && prefix==null) mutations = new Mutations(tc,values);
            } catch (AssumeRejected ignored) {
                seen.add(Mutations.values(tc));
                observer.record(tc,"generate",CaseOutcome.INVALID,false);
                invalid++;
                if (invalid >= 50 && valid < 10 && !settings.suppressed.contains(HealthCheck.FILTER_TOO_MUCH))
                    return new RunReport(RunStatus.ERROR, new RunStatistics(valid,invalid,0,0),
                        "Too many rejected cases", RunErrorKind.HEALTH_CHECK, HealthCheck.FILTER_TOO_MUCH, List.of());
                if (invalid > 458 + 100*valid) break;
            } catch (HegelException | InvalidArgument e) {
                throw e;
            } catch (RuntimeException | AssertionError failure) {
                observer.record(tc,"generate",CaseOutcome.INTERESTING,false);
                if (!settings.shrink || tc.choices.stream().anyMatch(TestCase.Branch.class::isInstance)) {
                    var leaf = tc;
                    int depth = 0;
                    while (settings.shrink && tc.reduceBranches() && leaf.choices.size()==1 &&
                            leaf.choices.getFirst() instanceof TestCase.Branch branch) {
                        depth++;
                        leaf = branch.child();
                    }
                    if (depth>0 && leaf.choices.size()==1 && leaf.choices.getFirst() instanceof TestCase.IntegerChoice node)
                        return new IntegerShrink(body,observer,failure,node,valid,invalid,depth).run();
                    if (depth>0 && leaf.choices.size()==2 &&
                            leaf.choices.getFirst() instanceof TestCase.IntegerChoice a &&
                            leaf.choices.getLast() instanceof TestCase.IntegerChoice b &&
                            BranchPairShrink.supports(a,b))
                        return new BranchPairShrink(a,b,depth,body,observer,failure,valid,invalid).run();
                    if (settings.shrink && tc.reduceBranches() && SiblingShrink.supports(tc))
                        return new SiblingShrink(tc,body,observer,failure,valid,invalid).run();
                    var trials = new ShrinkTrials(body,observer,failure,valid,invalid) {};
                    var values = Mutations.values(tc);
                    for (int i=0;i<4;i++)
                        if (trials.evaluate(values,"unreported",false).failure()==null) return trials.flaky();
                    var last = trials.evaluate(values,"final",false);
                    if (last.failure()==null) return trials.flaky();
                    return failed(last.tc(),last.failure(),trials.stats(),Tape.encode(last.tc().choices));
                }
                if (tc.countMaximum>=0 && tc.choices.size()==1+((TestCase.IntegerChoice)tc.choices.getFirst()).value().intValueExact())
                    return new CountedShrink(tc,root,body,observer,failure,valid,invalid).run();
                if (tc.choices.size()==1 && tc.choices.getFirst() instanceof TestCase.IntegerChoice node)
                    return new IntegerShrink(body,observer,failure,node,valid,invalid).run();
                if (tc.variableListMinimum()==2 && tc.variableListLimit()==2 &&
                    tc.choices.size()==2 && tc.choices.getFirst() instanceof TestCase.IntegerChoice a &&
                    tc.choices.getLast() instanceof TestCase.IntegerChoice b &&
                    a.lo().equals(b.lo()) && a.hi().equals(b.hi()) &&
                    BranchPairShrink.signedListBounds(a.lo(),a.hi()))
                    return new BranchPairShrink(a,b,0,body,observer,failure,valid,invalid).run();
                if (ListShrink.supports(tc))
                    return new ListShrink(tc,root,body,observer,failure,valid,invalid).run();
                return failed(tc, failure, new RunStatistics(valid,invalid,0,1), Tape.encode(tc.choices));
            }
            if (tc.choices.isEmpty()) break;
        }
        var stats = new RunStatistics(valid,invalid,0,0);
        if (valid == 0) return new RunReport(RunStatus.ERROR, stats, "No valid cases",
                                             RunErrorKind.UNSATISFIABLE, null, List.of());
        return new RunReport(RunStatus.PASSED, stats, List.of());
    }

    static RunReport failed(TestCase tc, Throwable error, RunStatistics stats, String blob) {
        var failure = new Failure(error.getClass().getName(), blob, null,
                                  error, tc.draws, tc.output, null);
        return new RunReport(RunStatus.FAILED, stats, List.of(failure));
    }
}
