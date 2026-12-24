package dev.hegel;

import java.math.BigInteger;
import java.util.*;
import java.util.function.*;
import static java.math.BigInteger.*;
import static java.lang.Math.*;
import dev.hegel.TestCase.IntegerChoice;

/** Fixed signed integer list (depth zero) or two integers under branches.
 * Keep endpoints exact,
 * bounding only the distances used by coordinated searches. */
final class BranchPairShrink extends ShrinkTrials {
    private record Pair(long x, long y) {
        long at(int i) { return i==0 ? x : y; }
        Pair with(int i, long v) { return i==0 ? new Pair(v,y) : new Pair(x,v); }
        boolean simpler(Pair other) {
            return x==other.x ? rank(y)<rank(other.y) : rank(x)<rank(other.x);
        }
    }

    private final int depth;
    private final BigInteger origin;
    private final boolean reflected;
    private final long lo, first, second;
    private Pair best, checkpoint;
    private int changed, improvements;
    private final Map<Pair,Boolean> cache = new HashMap<>();

    static boolean signedListBounds(BigInteger low, BigInteger high) {
        var limit = ONE.shiftLeft(60);
        return low.signum()<0 && high.signum()>=0 &&
            low.negate().compareTo(limit)<=0 && high.compareTo(limit)<=0;
    }

    static boolean supports(IntegerChoice a, IntegerChoice b) {
        if (!a.lo().equals(b.lo()) || a.lo().signum()!=0 && !a.hi().equals(b.hi())) return false;
        var origin = ZERO.max(a.lo()).min(a.hi());
        var limit = ONE.shiftLeft(60);
        return origin.subtract(a.lo()).compareTo(limit)<=0 &&
            a.hi().max(b.hi()).subtract(origin).compareTo(limit)<=0;
    }

    BranchPairShrink(IntegerChoice a, IntegerChoice b, int depth, Consumer<TestCase> body,
                     Hegel.Observer observer, Throwable failure, long valid, long invalid) {
        super(body,observer,failure,valid,invalid);
        this.depth = depth;
        origin = ZERO.max(a.lo()).min(a.hi());
        reflected = a.hi().signum()<0;
        lo = reflected ? 0 : distance(a.lo());
        first = reflected ? distance(a.lo()) : distance(a.hi());
        second = reflected ? first : distance(b.hi());
        best = checkpoint = new Pair(distance(a.value()),distance(b.value()));
    }

    private long distance(BigInteger x) {
        return (reflected ? origin.subtract(x) : x.subtract(origin)).longValueExact();
    }

    private BigInteger restore(long x) {
        return origin.add(valueOf(reflected ? -x : x));
    }

    private List<Object> tape(Pair p) {
        return IntegerShrink.wrap(List.of(restore(p.x),restore(p.y)),depth);
    }

    private enum Mode { REDUCE, PROBE, INSPECT, CONTINUATION }

    private boolean attempt(Pair p, Mode mode) {
        if (improvements>=500 || p.x<lo || p.x>first || p.y<lo || p.y>second) return false;
        boolean simpler = mode!=Mode.INSPECT && p.simpler(best);
        if (!simpler && mode==Mode.REDUCE) return false;
        if (mode==Mode.CONTINUATION) cache.remove(p);
        boolean fails = cache.computeIfAbsent(p,
            key -> evaluate(tape(key),"shrink",simpler).failure()!=null);
        if (!simpler || !fails) return false;
        improvements++;
        best = p;
        if (p.x!=checkpoint.x) changed |= 1;
        if (p.y!=checkpoint.y) changed |= 2;
        return true;
    }

    private boolean pair(long x, long y) { return attempt(new Pair(x,y),Mode.REDUCE); }
    private boolean replace(int i, long x) {
        return best.at(i)==x || attempt(best.with(i,x),Mode.REDUCE);
    }

    private static long rank(long x) { return 2*abs(x)-(x>0 ? 1 : 0); }
    private static long sign(long x) { return x<0 ? -1 : 1; }

    // Alternate signs until one side of the interval runs out.
    private long index(long x) {
        long paired = min(-lo,first);
        return abs(x)<=paired ? rank(x) : abs(x)+paired;
    }

    private long value(long j) {
        long paired = min(-lo,first);
        if (j<=2*paired) return j%2==1 ? (j+1)/2 : -(j/2);
        return lo==0 || first > -lo ? j-paired : paired-j;
    }

    private void probe(int i, long j) {
        if (j>=0 && j<=(i==0 ? first : second)-lo)
            attempt(best.with(i,value(j)),Mode.PROBE);
    }

    private static void search(LongPredicate test) {
        IntegerShrink.search(k -> k.bitLength()<63 && test.test(k.longValueExact()));
    }

    private void offset() {
        if (changed!=3 || best.x==0 || best.y==0) return;
        long a = best.x, b = best.y;
        for (int direction : new int[]{1,-1}) {
            if (direction<0 && lo>=0) break;
            search(k -> k<=min(abs(a),abs(b)) &&
                pair(direction*(a-sign(a)*k),direction*(b-sign(b)*k)));
        }
        changed = 0;
        checkpoint = best;
    }

    private void duplicates() {
        if (best.x!=best.y || best.x==0) return;
        pair(0,0);
        long x = best.x, dir = sign(x);
        search(k -> {
            long v = k>=63 ? 0 : dir*(abs(x)>>k);
            return pair(v,v);
        });
        for (int step : new int[]{2,1}) if (best.x!=0)
            search(k -> pair(best.x-dir*k*step,best.x-dir*k*step));
    }

    private void trivial() {
        replace(0,0);
        replace(1,0);
    }

    private void reorder() {
        if (rank(best.y)>=rank(best.x)) return;
        if (best.x<=second) pair(best.y,best.x);
        else {
            // Both integer spans can propose the same invalid donor.
            var repaired = new Pair(best.y,min(1,second));
            if (!attempt(repaired,Mode.CONTINUATION)) attempt(repaired,Mode.CONTINUATION);
        }
    }

    private void cut(List<Object> prefix) {
        evaluate(IntegerShrink.wrap(prefix,depth),"shrink",false);
    }

    private void deletions() {
        if (depth==0) {
            // A list returns nothing if either deletion pass runs out of choices.
            if (cache.keySet().stream().noneMatch(p -> p.x==best.y)) {
                cut(List.of(restore(best.y)));
                cut(List.of(restore(best.y)));
            }
            return;
        }
        cut(List.of());
        cut(List.of(restore(best.y>first ? min(1,first) : best.y)));
        cut(List.of(restore(best.x)));
        for (int width=8;width>=1;width--)
            cut(width==1 ? List.of(restore(best.y>first ? min(1,first) : best.y)) : List.of());
    }

    private void minimize(int i) {
        IntegerShrink.minimize(() -> valueOf(abs(best.at(i))),x -> {
            long v = x.longValueExact();
            if (!replace(i,v) && !(v>0 && replace(i,-v))) return false;
            offset();
            return true;
        },x -> replace(i,sign(best.at(i))*x.longValueExact()));
    }

    private void bisect(boolean inspect) {
        if (reflected) return;
        for (int i=0;i<2;i++) {
            long original=best.at(i);
            if (depth==0) replace(i,0);
            long a=0, b=best.at(i);
            while (b-a>1) {
                long mid=(a+b)/2;
                if (replace(i,mid)) b=mid;
                else a=mid;
            }
            if (inspect && original!=0 && best.at(i)==original)
                attempt(best.with(i,original-sign(original)),Mode.INSPECT);
        }
    }

    // Preserve the sum, moving the first coordinate as close to zero
    // as the second coordinate's bounds and the property permit.
    private void transfer() {
        long x=best.x, sum=x+best.y;
        if (x==0 || pair(0,sum)) return;
        long a=0, b=abs(x);
        while (b-a>1) {
            long mid=(a+b)/2, v=sign(x)*mid;
            if (pair(v,sum-v)) b=mid;
            else a=mid;
        }
    }

    private void together() {
        long x=best.x, y=best.y;
        search(k -> k<=abs(x) && pair(x-sign(x)*k,y-sign(x)*k));
    }

    private void scale() {
        long x=best.x, y=best.y;
        if (x==0 || y==0 || x<0 && pair(-x,-y)) return;
        var product=valueOf(x).multiply(valueOf(y)).abs();
        long edge=y>0 ? second : lo;
        for (long target : new long[]{edge, y*2, abs(y)<=abs(edge)/10 ? y*10 : edge}) {
            if (target<lo || target>second || abs(target)<=abs(y)) continue;
            long q=product.divide(valueOf(abs(target))).longValueExact();
            for (long i=q;i<=q+1 && i<abs(x);i++)
                if (pair(sign(x)*i,target)) return;
        }
    }

    private void bump() {
        long x=best.x, y=best.y, j=index(x);
        if (j==0) return;
        if (x<0) pair(-x,-y);
        long limit=second-lo;
        for (long a : j==1 ? new long[]{0} : new long[]{0,value(j-1)}) {
            pair(a,y);
            pair(a,0);
            boolean found=false;
            for (int k : new int[]{1,2,4}) {
                long b=index(y)+k;
                if (b<=limit && pair(a,value(b))) { found=true; break; }
            }
            if (found) continue;
            for (int k=1;k<=128 && k<=limit;k*=2) {
                pair(a,value(k-1));
                pair(a,value(k));
            }
            pair(a,value(limit));
        }
    }

    private void repeat(Runnable pass) {
        Pair before;
        do {
            before=best;
            pass.run();
        } while (!before.equals(best));
    }

    private void schedule(List<Runnable> passes) {
        while (true) {
            List<Runnable> improved=new ArrayList<>(), idle=new ArrayList<>();
            for (var pass : passes) {
                var before=best;
                pass.run();
                (best.equals(before) ? idle : improved).add(pass);
            }
            if (improved.isEmpty()) return;
            improved.addAll(idle);
            passes=improved;
        }
    }

    private void descend(int level) {
        if (level<depth) {
            schedule(List.of(() -> {
                if (level>0) for (int i=0;i<9;i++)
                    evaluate(IntegerShrink.wrap(List.of(),level),"shrink",false);
            }, () -> evaluate(IntegerShrink.wrap(List.of(),level+1),"shrink",false),
               () -> repeat(() -> descend(level+1))));
            return;
        }
        var passes = new ArrayList<Runnable>();
        passes.addAll(List.of(() -> repeat(this::duplicates), () -> repeat(this::trivial),
            this::reorder, this::deletions, () -> { pair(0,0); repeat(this::trivial); },
            () -> {
                for (int i=0;i<2;i++) {
                    replace(i,0);
                    if (best.at(i)<0 && replace(i,-best.at(i)) && depth==0) offset();
                }
            }, () -> repeat(() -> { minimize(0); minimize(1); }),
            () -> repeat(() -> bisect(false)),
            () -> { if (depth==0) repeat(() -> bisect(true)); }, this::offset, () -> repeat(this::transfer),
            this::together));
        if (depth==0) {
            passes.add(this::reorder);
            passes.add(() -> repeat(this::scale));
        }
        passes.addAll(List.of(this::bump, () -> {
                for (int i=0;i<2;i++) {
                    probe(i,index(best.at(i))+1);
                    probe(i,(i==0 ? first : second)-lo);
                }
            }, () -> {
                for (int i=0;i<2;i++) {
                    long anchor=index(best.at(i));
                    for (int d=1;d<=5;d++) {
                        probe(i,anchor+d);
                        probe(i,anchor-d);
                    }
                }
            }));
        schedule(passes);
    }

    RunReport run() {
        for (int i=0;i<5;i++) if (evaluate(tape(best),"unreported",false).failure()==null) return flaky();
        cache.put(best,true);
        if (depth==0) pair(0,0);
        descend(0);
        var last=evaluate(tape(best),"final",false);
        if (last.failure()==null) return flaky();
        return Hegel.failed(last.tc(),last.failure(),stats(),Tape.encode(last.tc().choices));
    }
}
