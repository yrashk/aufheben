package dev.hegel;

import java.math.BigInteger;
import java.util.*;
import java.util.function.*;
import static java.math.BigInteger.*;
import static dev.hegel.IntegerShrink.*;

/** Reduction passes for one fixed pair or variable-length list of nonnegative integers. */
final class ListShrink {
    private final Consumer<TestCase> body;
    private final Hegel.Observer observer;
    private final Throwable original;
    private final Stream rng;
    private final BigInteger hi;
    private final long maximum;
    private final int minimum;
    private final Set<List<Object>> partials = new HashSet<>();
    private final double probability;
    private int improvements;
    private long valid, invalid, interrupted, interesting = 1;
    private final Map<List<BigInteger>,Boolean> seen = new HashMap<>();
    private final Set<Integer> changed = new HashSet<>();
    private List<BigInteger> best, checkpoint;

    static boolean supports(TestCase tc) {
        var nodes = tc.choices;
        if (tc.variableListLimit()==2 && tc.variableListMinimum()==2)
            return nodes.size()==2 && nodes.get(0) instanceof TestCase.IntegerChoice a &&
                nodes.get(1) instanceof TestCase.IntegerChoice b && a.lo().signum()==0 &&
                b.lo().signum()==0 && a.hi().equals(b.hi());
        if (tc.variableListLimit()==0 || nodes.size()<3 || nodes.size()%2==0 ||
            !(nodes.get(1) instanceof TestCase.IntegerChoice first)) return false;
        for (int i=0; i<nodes.size(); i++) {
            if (i%2==0) {
                if (!(nodes.get(i) instanceof TestCase.Choice flag) ||
                    flag.value()!=(i+1<nodes.size())) return false;
            } else if (!(nodes.get(i) instanceof TestCase.IntegerChoice x) ||
                       x.lo().signum()!=0 || !x.hi().equals(first.hi())) return false;
        }
        return true;
    }

    ListShrink(TestCase tc, Stream rng, Consumer<TestCase> body, Hegel.Observer observer,
               Throwable failure, long valid, long invalid) {
        this.rng = rng;
        this.body = body;
        this.observer = observer;
        original = failure;
        this.valid = valid;
        this.invalid = invalid;
        maximum = tc.variableListLimit();
        minimum = tc.variableListMinimum();
        probability = minimum==maximum ? 0 : ((TestCase.Choice)tc.choices.getFirst()).p();
        hi = ((TestCase.IntegerChoice)tc.choices.get(1)).hi();
        best = checkpoint = tc.choices.stream().filter(TestCase.IntegerChoice.class::isInstance)
            .map(n -> ((TestCase.IntegerChoice)n).value()).toList();
        seen.put(best,true);
    }

    private ArrayList<Object> tape(List<BigInteger> xs) {
        if (minimum==maximum) return new ArrayList<>(xs);
        var result = new ArrayList<Object>();
        for (var x : xs) {
            result.add(true);
            result.add(x);
        }
        result.add(false);
        return result;
    }

    private record Trial(TestCase tc, Throwable failure) {}

    private Trial evaluate(List<Object> prefix, String phase, boolean eligible) {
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

    private enum Mode { REDUCE, INSPECT, PROBE, CONTINUATION }

    private boolean better(List<BigInteger> xs) {
        if (xs.size()!=best.size()) return xs.size()<best.size();
        for (int i=0; i<xs.size(); i++) {
            int cmp = xs.get(i).compareTo(best.get(i));
            if (cmp!=0) return cmp<0;
        }
        return false;
    }

    private boolean attempt(List<BigInteger> xs) { return attempt(xs,Mode.REDUCE); }

    private boolean attempt(List<BigInteger> xs, Mode mode) {
        if (improvements >= 500 || xs.size()<minimum) return false;
        boolean better = better(xs);
        if (!better && mode==Mode.REDUCE) return false;
        boolean eligible = better && mode!=Mode.INSPECT;
        xs = List.copyOf(xs);
        Boolean fails = seen.get(xs);
        if (fails==null || mode==Mode.CONTINUATION) {
            if (mode==Mode.PROBE) rng.spawn();
            fails = evaluate(tape(xs),"shrink",eligible).failure()!=null;
            seen.put(xs,fails);
        }
        if (!eligible || !fails) return false;
        improvements++;
        best = xs;
        if (best.size()!=checkpoint.size()) changed.clear();
        else for (int i=0; i<best.size(); i++)
            if (!best.get(i).equals(checkpoint.get(i))) changed.add(i);
        return true;
    }

    private boolean replace(int i, BigInteger x, Mode mode) {
        if (x.equals(best.get(i))) return true;
        if (x.signum()<0 || x.compareTo(hi)>0) return false;
        var xs = new ArrayList<>(best);
        xs.set(i,x);
        return attempt(xs,mode);
    }

    private void offset() {
        var base = best;
        var active = changed.stream().filter(i -> base.get(i).signum()>0).toList();
        if (active.size()<2) return;
        BigInteger limit = active.stream().map(base::get).min(BigInteger::compareTo).orElseThrow();
        search(k -> {
            if (k.compareTo(limit)>0) return false;
            var xs = new ArrayList<>(base);
            for (int i : active) xs.set(i,base.get(i).subtract(k));
            return attempt(xs);
        });
        changed.clear();
        checkpoint = best;
    }

    private void binary() {
        List<BigInteger> old;
        do {
            old = best;
            for (int j=0; j<best.size(); j++) {
                int i = j;
                minimize(() -> best.get(i), x -> {
                    if (!replace(i,x,Mode.REDUCE)) return false;
                    offset();
                    return true;
                }, x -> replace(i,x,Mode.REDUCE));
            }
        } while (!old.equals(best));
    }

    private void group(List<Integer> positions) {
        Predicate<BigInteger> lower = x -> {
            if (x.signum()<0) return false;
            var xs = new ArrayList<>(best);
            for (int i : positions) xs.set(i,x);
            return attempt(xs);
        };
        lower.test(ZERO);
        int i = positions.getFirst();
        BigInteger base = best.get(i);
        search(k -> lower.test(base.shiftRight(k.intValueExact())));
        for (var step : List.of(TWO,ONE))
            search(k -> lower.test(best.get(i).subtract(k.multiply(step))));
    }

    private void duplicates() {
        if (best.size()<2) return;
        attempt(List.of());
        List<BigInteger> old;
        do {
            old = best;
            for (var x : new LinkedHashSet<>(old)) {
                if (x.signum()==0) continue;
                var positions = new ArrayList<Integer>();
                for (int i=0; i<old.size(); i++) if (old.get(i).equals(x)) positions.add(i);
                if (positions.size()<2) continue;
                group(positions);
                if (positions.size()<3 || positions.size()>8) continue;
                for (Integer skip : positions) {
                    if (positions.stream().anyMatch(i -> !best.get(i).equals(x))) break;
                    var rest = new ArrayList<>(positions);
                    rest.remove(skip);
                    group(rest);
                }
            }
        } while (!old.equals(best));
    }

    private void deleteSpans() {
        List<BigInteger> old;
        do {
            old = best;
            int previous=-1;
            for (int k=0; k<2*best.size(); k++) {
                var xs = new ArrayList<>(best);
                xs.remove(k/2);
                if (xs.size()>=minimum) attempt(xs);
                else if (previous!=k/2) {
                    previous=k/2;
                    raw(tape(xs));
                }
            }
        } while (!old.equals(best));
    }

    private static BigInteger numeric(Object slot) {
        return slot instanceof BigInteger n ? n : Boolean.TRUE.equals(slot) ? ONE : ZERO;
    }

    // Deleting slots may put a continuation into an integer slot or vice versa.
    // A prefix without a stop flag can interrupt the draw before a list is returned.
    private void raw(List<Object> slots) {
        var xs = new ArrayList<BigInteger>();
        for (int i=0; i<slots.size(); i++) {
            var x = numeric(slots.get(i));
            if (i%2==1) xs.add(x);
            else if (xs.size()>=minimum && x.signum()==0) {
                attempt(xs);
                return;
            }
        }
        boolean more = slots.size()%2==1;
        for (var full : seen.keySet())
            if (full.size()>=xs.size()+(more ? 1 : 0) && full.subList(0,xs.size()).equals(xs)) return;
        var prefix = tape(xs);
        prefix.removeLast();
        if (more) prefix.add(true);
        for (var path : partials)
            if (path.size()>prefix.size() && path.subList(0,prefix.size()).equals(prefix)) return;
        partials.add(prefix);
        evaluate(prefix,"shrink",false);
    }

    private List<Object> cut(List<Object> slots, int i, int k) {
        var shorter = new ArrayList<>(slots);
        shorter.subList(i,i+k).clear();
        raw(shorter);
        return shorter;
    }

    private boolean forced(int index) {
        return index%2==0 && (index/2<minimum || index/2==maximum);
    }

    // Equality of a typed window finds the previous occurrence. Forced
    // markers decide eligibility only after this lookup.
    private void repeatCuts(List<Object> slots) {
        record Cut(int start, int end) {}
        var cuts = new TreeSet<>(Comparator.comparingInt(Cut::start)
            .thenComparingInt(Cut::end).reversed());
        for (int width=4; width>0; width--) {
            var last = new HashMap<List<Object>,Integer>();
            for (int i=0; i+width<=slots.size(); i++) {
                var prev = last.put(slots.subList(i,i+width),i);
                if (prev==null || i-prev<2) continue;
                boolean same = true;
                for (int k=0; k<width; k++) same &= forced(prev+k)==forced(i+k);
                if (same) cuts.add(new Cut(prev,i));
            }
        }
        for (var span : cuts) {
            var current = tape(best);
            if (span.end()<=current.size()) cut(current,span.start(),span.end()-span.start());
        }
    }

    private void chunks() {
        var slots = tape(best);
        int n = slots.size();
        for (int k=Math.min(5,n-1); k>0; k--)
            for (int i=0; i+k<=n; i++) cut(slots,i,k);
        for (int k=Math.min(8,n-1); k>0; k--) {
            for (int i=n-k-1; i>=0; i--) {
                var shorter = cut(slots,i,k);
                if (i==0) continue;
                var x = numeric(slots.get(i-1));
                if (x.signum()==0) continue;
                shorter.set(i-1,x.subtract(ONE));
                raw(shorter);
            }
        }
        repeatCuts(slots);
        slots = tape(best);
        for (int k=slots.size(); k>0; k/=2) {
            for (int i=0; i+k<=slots.size();) {
                if (numeric(slots.get(i)).signum()==0) { i++; continue; }
                var zeroed = new ArrayList<>(slots);
                Collections.fill(zeroed.subList(i,i+k),ZERO);
                boolean forced = i+k==slots.size() && best.size()==maximum;
                for (int j=0;j<minimum;j++) forced |= i<=2*j && 2*j<i+k;
                if (!forced) raw(zeroed);
                i += k;
            }
        }
    }

    private boolean pair(int i, BigInteger a, int j, BigInteger b) {
        var xs = new ArrayList<>(best);
        xs.set(i,a);
        xs.set(j,b);
        return attempt(xs);
    }

    private void extend(List<BigInteger> xs) {
        var prefix = tape(xs);
        prefix.set(prefix.size()-1,true);
        for (int k=0; k<3; k++) raw(prefix);
    }

    private void balance(int i, int j) {
        BigInteger total = best.get(i).add(best.get(j));
        BigInteger left = ZERO, right = best.get(i);
        if (total.compareTo(hi)<=0 && pair(i,ZERO,j,total)) return;
        while (right.subtract(left).compareTo(ONE)>0) {
            var mid = left.add(right).shiftRight(1);
            var other = total.subtract(mid);
            if (other.compareTo(hi)<=0 && pair(i,mid,j,other)) right = mid;
            else left = mid;
        }
    }

    private void decreasePair(int i, int j) {
        var x = best.get(i);
        var y = best.get(j);
        search(k -> k.compareTo(x.min(y))<=0 && pair(i,x.subtract(k),j,y.subtract(k)));
    }

    private void bump(int i, BigInteger v, BigInteger next) {
        for (int k : new int[]{1,2,4}) {
            var y = next.add(valueOf(k));
            if (y.compareTo(hi)<=0 && pair(i,v,i+1,y)) return;
        }
        for (int k=1; k<=128 && valueOf(k).compareTo(hi)<=0; k*=2) {
            pair(i,v,i+1,valueOf(k-1));
            pair(i,v,i+1,valueOf(k));
        }
        pair(i,v,i+1,hi);
    }

    private static Set<BigInteger> targets(BigInteger x) {
        return new LinkedHashSet<>(List.of(ZERO,x.subtract(ONE)));
    }

    private void coordinated() {
        int n = best.size();
        List<BigInteger> old;
        do {
            old = best;
            for (int gap=1; gap<n && gap<8; gap++)
                for (int i=n-gap-1; i>=0; i--) balance(i,i+gap);
        } while (!old.equals(best));
        for (int i=0; i<n; i++)
            for (int j=i+1; j<n && j<=i+3; j++) decreasePair(i,j);

        if (minimum==maximum) {
            var next = best.get(1);
            if (best.getFirst().signum()>0)
                for (var v : targets(best.getFirst())) {
                    pair(0,v,1,next);
                    bump(0,v,next);
                }
            return;
        }
        // Lower-and-bump measures gaps in tape slots, including the flags.
        if (n<maximum && attempt(best.subList(0,n-1))) return;
        for (int i=0; i<n; i++) {
            if (attempt(best.subList(0,i))) return;
            if (best.get(i).signum()==0) continue;
            for (var v : targets(best.get(i))) {
                var xs = new ArrayList<>(best);
                xs.set(i,v);
                attempt(xs);
                if (attempt(xs.subList(0,i+1)) && best.size()<n) return;
                if (i==n-1 && n<maximum) extend(xs);
            }
        }
        for (int i=0; i<n-1; i++) {
            if (best.get(i).signum()==0) continue;
            var next = best.get(i+1);
            for (var v : targets(best.get(i))) bump(i,v,next);
        }
        for (int i=0; i<n-1; i++) {
            if (best.get(i).signum()==0 && i+2<n) continue;
            for (var v : targets(best.get(i))) {
                if (v.signum()<0) continue;
                var xs = new ArrayList<>(best.subList(0,i+2));
                xs.set(i,v);
                if (i+2<n) {
                    if (attempt(xs)) return;
                } else if (n<maximum) extend(xs);
            }
        }
    }

    private void redistribute() {
        if (best.size()>1) {
            if (best.stream().reduce(ZERO,BigInteger::add).compareTo(hi)>0) {
                coordinated();
                return;
            }
            List<BigInteger> old;
            do {
                old = best;
                for (int gap=1; gap<Math.min(8,best.size()); gap++)
                    for (int j=best.size()-1; j>=gap; j--)
                        pair(j-gap,ZERO,j,best.get(j-gap).add(best.get(j)));
            } while (!old.equals(best));
            if (best.size()<maximum) attempt(best.subList(0,best.size()-1));
        }
        for (int k=1; k<best.size(); k++) attempt(best.subList(0,k));
        for (var target : targets(best.getLast())) {
            if (target.signum()<0) continue;
            var xs = new ArrayList<>(best);
            xs.set(xs.size()-1,target);
            attempt(xs);
            if (best.size()<maximum) extend(xs);
        }
    }

    private void bisect() {
        List<BigInteger> old;
        do {
            old = best;
            for (int i=0; i<best.size(); i++) {
                BigInteger a = ZERO, b = best.get(i);
                while (b.subtract(a).compareTo(ONE)>0) {
                    var mid = a.add(b).shiftRight(1);
                    if (replace(i,mid,Mode.REDUCE)) b = mid;
                    else a = mid;
                }
            }
        } while (!old.equals(best));
    }

    private void probe() {
        for (int i=0; i<best.size(); i++) {
            replace(i,best.get(i).add(ONE),Mode.PROBE);
            replace(i,hi,Mode.PROBE);
        }
        if (!best.isEmpty() && best.size()<maximum) {
            var child = rng.spawn();
            var xs = new ArrayList<>(best);
            while (true) {
                xs.add(Integers.draw(child,ZERO,hi));
                if (xs.size()==maximum || !child.continueList(probability)) {
                    attempt(xs,Mode.CONTINUATION);
                    break;
                }
                if (xs.size()==best.size()+8) {
                    var partial = tape(xs);
                    partial.set(partial.size()-1,true);
                    evaluate(partial,"shrink",false);
                    break;
                }
            }
        }
        for (int i=0; i<best.size(); i++)
            for (int d=1; d<=5; d++) {
                replace(i,best.get(i).add(valueOf(d)),Mode.INSPECT);
                replace(i,best.get(i).subtract(valueOf(d)),Mode.INSPECT);
            }
    }

    private RunStatistics stats() { return new RunStatistics(valid,invalid,interrupted,interesting); }

    private RunReport flaky() {
        return new RunReport(RunStatus.ERROR,stats(),"List failure changed during replay",
                             RunErrorKind.FLAKY,null,List.of());
    }

    RunReport run() {
        for (int i=0; i<5; i++) if (evaluate(tape(best),"unreported",false).failure()==null) return flaky();
        for (int i=0; i<best.size(); i++)
            if (best.get(i).compareTo(TEN)<=0) replace(i,ZERO,Mode.INSPECT);
        boolean fixed = minimum==maximum;
        if (fixed) attempt(List.of(ZERO,ZERO));
        boolean early = false, afterDelete = false, groupsFirst = false;
        List<BigInteger> start;
        do {
            start = best;
            if (early) binary();
            // Prioritize successful passes, keeping stable order on ties.
            if (fixed) duplicates();
            else if (groupsFirst) {
                duplicates();
                int n = best.size();
                deleteSpans();
                if (best.size()<n) groupsFirst = false;
            } else {
                deleteSpans();
                var beforeGroups = best;
                duplicates();
                groupsFirst = start.size()==best.size() && !beforeGroups.equals(best);
            }
            if (afterDelete) binary();
            if (minimum>0) attempt(Collections.nCopies(minimum,ZERO));
            List<BigInteger> previous;
            do {
                previous = best;
                for (int i=0; i<best.size(); i++) replace(i,ZERO,Mode.REDUCE);
            } while (!fixed && previous!=best);
            if (fixed) {
                if (attempt(best.stream().sorted().toList()))
                    for (int i=0;i<2;i++) replace(i,ZERO,Mode.REDUCE);
                var tail = best.getLast();
                if (improvements < 500 && seen.keySet().stream().noneMatch(xs -> xs.getFirst().equals(tail)))
                    for (int i=0;i<2;i++) evaluate(List.of(tail),"shrink",false);
            } else if (best.size()>1) {
                attempt(best.stream().sorted().toList());
                chunks();
            }
            var before = best;
            if (!early && !afterDelete) binary();
            afterDelete = minimum>1 && best.size()==minimum && start.size()>minimum && !before.equals(best);
            early = best.size()>1 && start.size()==best.size() && !before.equals(best);
            bisect();
            offset();
            if (fixed) coordinated();
            else if (!best.isEmpty()) redistribute();
            probe();
        } while (!start.equals(best));
        var last = evaluate(tape(best),"final",false);
        if (last.failure()==null) return flaky();
        return Hegel.failed(last.tc(),last.failure(),stats(),Tape.encode(last.tc().choices));
    }
}
