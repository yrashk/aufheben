package dev.hegel;

import java.util.List;
import java.util.function.Consumer;

/** Replay shrink candidates and preserve callback outcomes for sequence reducers. */
abstract class ShrinkTrials {
    private final Consumer<TestCase> body;
    private final Hegel.Observer observer;
    private final Throwable original;
    private long valid, invalid, interrupted, interesting = 1;

    ShrinkTrials(Consumer<TestCase> body, Hegel.Observer observer, Throwable failure,
                 long valid, long invalid) {
        this.body = body;
        this.observer = observer;
        original = failure;
        this.valid = valid;
        this.invalid = invalid;
    }

    record Trial(TestCase tc, Throwable failure) {}

    Trial evaluate(List<Object> prefix, String phase, boolean eligible) {
        var tc = TestCase.shrinking(prefix);
        Throwable failure = null;
        CaseOutcome outcome;
        try {
            body.accept(tc);
            outcome = CaseOutcome.VALID;
            valid++;
        } catch (TestCase.Overrun e) {
            outcome = CaseOutcome.OVERRUN;
            interrupted++;
        } catch (AssumeRejected e) {
            outcome = CaseOutcome.INVALID;
            invalid++;
        } catch (HegelException e) {
            throw e;
        } catch (RuntimeException | AssertionError e) {
            outcome = CaseOutcome.INTERESTING;
            interesting++;
            if (original.getClass()==e.getClass() && prefix.equals(Mutations.values(tc))) failure = e;
        }
        observer.record(tc,phase,outcome,eligible && failure!=null);
        return new Trial(tc,failure);
    }

    RunStatistics stats() { return new RunStatistics(valid,invalid,interrupted,interesting); }

    RunReport flaky() {
        return new RunReport(RunStatus.ERROR,stats(),"List failure changed during replay",
                             RunErrorKind.FLAKY,null,List.of());
    }

}
