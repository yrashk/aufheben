package dev.hegel;

import java.math.BigInteger;
import java.util.*;
import java.util.function.*;
import static java.math.BigInteger.*;
import dev.hegel.TestCase.IntegerChoice;

/** Search the underlying integer choice, even when a generator maps it to another type. */
final class IntegerShrink {
    private final Consumer<TestCase> body;
    private final Hegel.Observer observer;
    private final Throwable original;
    private final IntegerChoice initial;
    private final BigInteger origin, lo, hi;
    private final boolean reflected;
    private final Map<BigInteger,Boolean> seen = new HashMap<>();
    private BigInteger best;
    private final int depth;
    private final ShrinkTrials nested;
    private long valid, invalid, interesting = 1;

    IntegerShrink(Consumer<TestCase> body, Hegel.Observer observer, Throwable failure,
                  IntegerChoice initial, long valid, long invalid) {
        this(body,observer,failure,initial,valid,invalid,0);
    }

    IntegerShrink(Consumer<TestCase> body, Hegel.Observer observer, Throwable failure,
                  IntegerChoice initial, long valid, long invalid, int depth) {
        this.depth = depth;
        this.nested = depth==0 ? null : new ShrinkTrials(body,observer,failure,valid,invalid) {};
        this.body = body;
        this.observer = observer;
        this.original = failure;
        this.initial = initial;
        this.valid = valid;
        this.invalid = invalid;
        // Translate one-sided intervals to distances from the endpoint nearest zero.
        reflected = initial.hi().signum()<0;
        origin = ZERO.max(initial.lo()).min(initial.hi());
        lo = reflected ? ZERO : initial.lo().subtract(origin);
        hi = reflected ? origin.subtract(initial.lo()) : initial.hi().subtract(origin);
        best = reflected ? origin.subtract(initial.value()) : initial.value().subtract(origin);
        seen.put(best,true);
    }

    private record Trial(TestCase tc, Throwable failure) {}

    private Trial evaluate(BigInteger x, String phase, boolean eligible) {
        BigInteger value = reflected ? origin.subtract(x) : origin.add(x);
        if (depth>0) {
            var trial = nested.evaluate(wrap(List.of(value),depth),phase,eligible);
            return new Trial(trial.tc(),trial.failure());
        }
        var tc = new TestCase(null,null,List.of(value));
        Throwable failure = null;
        CaseOutcome outcome;
        try {
            body.accept(tc);
            outcome = CaseOutcome.VALID;
            valid++;
        } catch (AssumeRejected e) {
            outcome = CaseOutcome.INVALID;
            invalid++;
        } catch (HegelException e) {
            throw e;
        } catch (RuntimeException | AssertionError e) {
            outcome = CaseOutcome.INTERESTING;
            interesting++;
            if (original.getClass()==e.getClass() && tc.choices.equals(List.of(
                    new IntegerChoice(initial.lo(),initial.hi(),value)))) failure = e;
        }
        observer.record(tc,phase,outcome,eligible && failure!=null);
        return new Trial(tc,failure);
    }

    private RunStatistics stats() { return depth>0 ? nested.stats() : new RunStatistics(valid,invalid,0,interesting); }

    private RunReport flaky() {
        return new RunReport(RunStatus.ERROR,stats(),"Integer failure changed during replay",
                             RunErrorKind.FLAKY,null,List.of());
    }

    private static BigInteger rank(BigInteger x) {
        return x.abs().shiftLeft(1).subtract(x.signum()>0 ? ONE : ZERO);
    }

    private enum Mode { REDUCE, PROBE, INSPECT }

    private boolean replace(BigInteger x, Mode mode) {
        if (x.equals(best)) return true;
        if (x.compareTo(lo)<0 || x.compareTo(hi)>0) return false;
        boolean better = rank(x).compareTo(rank(best))<0;
        if (!better && mode==Mode.REDUCE) return false;
        boolean eligible = better && mode!=Mode.INSPECT;
        boolean coarse = depth==0 && initial.lo().signum()==0 && initial.value().compareTo(BigInteger.TEN)<=0 && x.signum()==0;
        boolean fails = seen.computeIfAbsent(x, v -> sibling==null
            ? evaluate(v,"shrink",eligible && !coarse).failure()!=null
            : sibling.test(reflected ? origin.subtract(v) : origin.add(v),eligible));
        if (!eligible || !fails) return false;
        best = x;
        return true;
    }

    private boolean lower(BigInteger x) {
        return replace(x,Mode.REDUCE) || x.signum()>0 && replace(x.negate(),Mode.REDUCE);
    }

    private void neighbor(int delta, BigInteger anchor) {
        BigInteger paired = lo.negate().min(hi);
        BigInteger index = anchor.abs().compareTo(paired)<=0 ? rank(anchor) : anchor.abs().add(paired);
        index = index.add(valueOf(delta));
        if (index.signum()<0 || index.compareTo(hi.subtract(lo))>0) return;
        BigInteger x;
        if (index.compareTo(paired.shiftLeft(1))<=0)
            x = index.testBit(0) ? index.add(ONE).shiftRight(1) : index.shiftRight(1).negate();
        else x = hi.compareTo(lo.negate())>0 ? index.subtract(paired) : paired.subtract(index);
        replace(x,Mode.PROBE);
    }

    static void search(Predicate<BigInteger> attempt) {
        BigInteger k = ONE;
        while (attempt.test(k)) k = k.compareTo(valueOf(5))<0 ? k.add(ONE) : k.shiftLeft(1);
        if (k.compareTo(valueOf(5))<=0) return;
        BigInteger a = k.shiftRight(1), b = k;
        while (b.subtract(a).compareTo(ONE)>0) {
            BigInteger mid = a.add(b).shiftRight(1);
            if (attempt.test(mid)) a = mid;
            else b = mid;
        }
    }

    static void minimize(Supplier<BigInteger> current, Predicate<BigInteger> attempt,
                         Predicate<BigInteger> prefix) {
        attempt.test(ZERO);
        attempt.test(ONE);
        BigInteger start = current.get();
        int size = start.bitLength();
        search(k -> k.compareTo(valueOf(size))<0 &&
            attempt.test(start.mod(ONE.shiftLeft(size-k.intValueExact()))));
        BigInteger top = current.get();
        if (top.bitLength()>8) {
            attempt.test(top.shiftRight(top.bitLength()-8));
            attempt.test(top.and(valueOf(255)));
        }
        while (current.get().signum()>0) {
            BigInteger before = current.get();
            search(k -> attempt.test(before.shiftRight(k.intValueExact())));
            for (int d : new int[]{3,5,7,10})
                if (current.get().compareTo(valueOf(d))>=0) attempt.test(current.get().divide(valueOf(d)));
            BigInteger n = current.get();
            for (int i=2; i<=1000 && valueOf(i*i).compareTo(n)<=0; i++) {
                BigInteger d = valueOf(i);
                if (n.mod(d).signum()!=0) continue;
                if (i>7) attempt.test(current.get().divide(d));
                do { n = n.divide(d); } while (n.mod(d).signum()==0);
            }
            if (n.compareTo(valueOf(7))>0) attempt.test(current.get().divide(n));
            for (BigInteger radix : List.of(TEN,TWO)) {
                n = current.get();
                BigInteger power = radix;
                while (power.compareTo(n)<0 && n.mod(power).signum()==0) {
                    BigInteger next = power.multiply(radix);
                    if (n.mod(next).signum()!=0) { attempt.test(power); break; }
                    power = next;
                }
            }
            for (BigInteger step : List.of(TWO,ONE)) {
                BigInteger base = current.get();
                search(k -> base.compareTo(k.multiply(step))>=0 && attempt.test(base.subtract(k.multiply(step))));
            }
            if (before.equals(current.get())) break;
        }
        BigInteger distance = current.get();
        int bits = distance.bitLength(), step = 1;
        for (int keep=2; bits>8 && keep<bits; keep+=step) {
            if (prefix.test(distance.shiftRight(bits-keep))) break;
            if (keep>=8 && Integer.bitCount(keep)==1) step = keep/2;
        }
    }

    RunReport run() {
        for (int i=0; i<5; i++) if (evaluate(best,"unreported",false).failure()==null) return flaky();
        descend(0);
        var last = evaluate(best,"final",false);
        if (last.failure()==null) return flaky();
        return Hegel.failed(last.tc(),last.failure(),stats(),Tape.encode(last.tc().choices));
    }

    static List<Object> wrap(List<Object> values, int levels) {
        for (int i=0;i<levels;i++) values = List.of(new TestCase.ChildValues(values));
        return values;
    }

    // Reuse the scalar passes while the caller owns the other sibling
    // and the cache keyed by complete root tapes. Null means deletion.
    private BiPredicate<BigInteger,Boolean> sibling;

    BigInteger shrinkSibling(BiPredicate<BigInteger,Boolean> probe) {
        sibling = probe;
        scalar();
        return reflected ? origin.subtract(best) : origin.add(best);
    }

    private void deleteChild(int level) {
        // The individual deletion and eight chunk sizes all interrupt a
        // singleton. Interrupted callback prefixes are never cached.
        if (level>0) for (int i=0;i<9;i++) {
            if (sibling!=null) sibling.test(null,false);
            else nested.evaluate(wrap(List.of(),level),"shrink",false);
        }
    }

    private void descend(int level) {
        if (level==depth) {
            scalar();
            return;
        }
        schedule(List.of(() -> deleteChild(level),
            () -> nested.evaluate(wrap(List.of(),level+1),"shrink",false),
            () -> descend(level+1)),null);
    }

    private void scalar() {
        Runnable bisect = () -> {
            BigInteger a = ZERO, b = reflected ? ZERO : best;
            while (b.subtract(a).compareTo(ONE)>0) {
                BigInteger mid = a.add(b).shiftRight(1);
                if (replace(mid,Mode.REDUCE)) b = mid;
                else a = mid;
            }
        };
        Runnable mutate = () -> {
            BigInteger anchor = best;
            for (int d=1; d<=5; d++) {
                neighbor(d,anchor);
                neighbor(-d,anchor);
            }
        };
        // Bind deletion and individual minimization bisect independently.
        List<Runnable> passes = List.of(
            () -> replace(ZERO,Mode.REDUCE), () -> deleteChild(depth),
            () -> { if (best.signum()<0) replace(best.negate(),Mode.REDUCE); },
            () -> minimize(() -> best.abs(),this::lower,
                       x -> replace(best.signum()<0 ? x.negate() : x,Mode.REDUCE)),
            bisect, () -> {
                BigInteger before = best;
                bisect.run();
                if (best.equals(before)) replace(best.subtract(valueOf(best.signum())),Mode.INSPECT);
            }, () -> {
                neighbor(1,best);
                replace(lo.negate().compareTo(hi)>=0 ? lo : hi,Mode.PROBE);
            }, mutate);
        schedule(passes,mutate);
    }

    private void schedule(List<Runnable> passes, Runnable mutate) {
        while (true) {
            var improved = new ArrayList<Runnable>();
            var idle = new ArrayList<Runnable>();
            for (var pass : passes) {
                BigInteger before = best, old;
                do {
                    old = best;
                    pass.run();
                } while (pass != mutate && !old.equals(best));
                (before.equals(best) ? idle : improved).add(pass);
            }
            if (improved.isEmpty()) break;
            improved.addAll(idle);
            passes = improved;
        }
    }
}
