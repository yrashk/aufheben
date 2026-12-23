package dev.hegel;

import java.math.BigInteger;
import java.util.*;
import java.util.function.Consumer;
import dev.hegel.TestCase.IntegerChoice;
import static java.math.BigInteger.*;

/** Two independently consumed scalar branches. Order the tape by creation,
 * leaving draw order (and any interruption) to the original callback. */
final class SiblingShrink extends ShrinkTrials {
    private final IntegerChoice[] leaves = new IntegerChoice[2];
    private final BigInteger[] best = new BigInteger[2];
    private final Map<List<BigInteger>,Boolean> cache = new HashMap<>();
    private final Consumer<TestCase> body;
    private final Hegel.Observer observer;
    private final Throwable failure;

    static boolean supports(TestCase tc) {
        return tc.choices.size()==2 && tc.choices.stream().allMatch(n ->
            n instanceof TestCase.Branch b && b.child().choices.size()==1 &&
            b.child().choices.getFirst() instanceof IntegerChoice);
    }

    SiblingShrink(TestCase tc, Consumer<TestCase> body, Hegel.Observer observer, Throwable failure,
                  long valid, long invalid) {
        super(body,observer,failure,valid,invalid);
        this.body = body;
        this.observer = observer;
        this.failure = failure;
        for (int i=0;i<2;i++) {
            var child = ((TestCase.Branch)tc.choices.get(i)).child();
            leaves[i] = (IntegerChoice)child.choices.getFirst();
            best[i] = leaves[i].value();
        }
    }

    private static List<Object> tape(BigInteger... values) {
        List<Object> result = new ArrayList<>();
        for (var x : values)
            result.add(new TestCase.ChildValues(x==null ? List.of() : List.of(x)));
        return result;
    }

    private void interrupt(BigInteger... values) {
        evaluate(tape(values),"shrink",false);
    }

    private void structural(boolean first) {
        var a = best[0];
        var b = best[1];
        var left = leaves[0];
        var right = leaves[1];
        // An out-of-domain donor is indexed relative to the receiver's
        // simplest value on the first deletion pass.
        var prefix = b;
        if (first && (b.compareTo(left.lo())<0 || b.compareTo(left.hi())>0)) {
            prefix = ZERO.max(left.lo()).min(left.hi());
            if (!b.equals(ZERO.max(right.lo()).min(right.hi())) && !left.lo().equals(left.hi()))
                prefix = prefix.equals(left.hi()) ? prefix.subtract(ONE) : prefix.add(ONE);
        }
        var key = prefix;
        if (cache.keySet().stream().noneMatch(pair -> pair.getFirst().equals(key))) {
            interrupt(b);
            interrupt(b);
        }
        if (a.equals(b)) interrupt(null,null);
        interrupt(null,null);
        interrupt(null,b);
        interrupt(a,null);
    }

    private void descend() {
        for (int i=0;i<2;i++) {
            int index = i;
            var node = new IntegerChoice(leaves[i].lo(),leaves[i].hi(),best[i]);
            var scalar = new IntegerShrink(body,observer,failure,node,0,0,1);
            best[i] = scalar.shrinkSibling((value,eligible) -> {
                var pair = best.clone();
                pair[index] = value;
                if (value==null) {
                    interrupt(pair);
                    return false;
                }
                return cache.computeIfAbsent(List.of(pair),
                    k -> evaluate(tape(pair),"shrink",eligible).failure()!=null);
            });
        }
    }

    RunReport run() {
        for (int i=0;i<5;i++)
            if (evaluate(tape(best),"unreported",false).failure()==null) return flaky();
        var initial = List.of(best);
        cache.put(initial,true);
        structural(true);
        List<BigInteger> before;
        do {
            before = List.of(best);
            descend();
        } while (!before.equals(List.of(best)));
        if (!before.equals(initial)) {
            descend();
            structural(false);
        }
        var last = evaluate(tape(best),"final",false);
        if (last.failure()==null) return flaky();
        return Hegel.failed(last.tc(),last.failure(),stats(),Tape.encode(last.tc().choices));
    }
}
