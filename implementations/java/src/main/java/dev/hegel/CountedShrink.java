package dev.hegel;

import java.math.BigInteger;
import java.util.*;
import java.util.function.Consumer;

/** Count-first integer sequences. Only the callback decides if a prefix fails. */
final class CountedShrink extends ShrinkTrials {
    private final Stream root;
    private final int hi;
    private final boolean sized;
    private final int[] initial;
    private final Set<List<Object>> seen = new HashSet<>();

    CountedShrink(TestCase tc, Stream rng, Consumer<TestCase> body, Hegel.Observer observer,
                  Throwable failure, long valid, long invalid) {
        super(body,observer,failure,valid,invalid);
        root = rng;
        hi = tc.countMaximum;
        sized = tc.sizedCount;
        initial = tc.choices.stream().mapToInt(c -> ((TestCase.IntegerChoice)c).value().intValueExact()).toArray();
        seen.add(tape(initial));
    }

    private static List<Object> tape(int[] xs) {
        return Arrays.stream(xs).mapToObj(x -> (Object)BigInteger.valueOf(x)).toList();
    }
    private static int[] zeros(int n) {
        var xs = new int[n+1];
        xs[0] = n;
        return xs;
    }
    private static int[] with(int[] xs, int i, int x) {
        var copy = xs.clone();
        copy[i] = x;
        return copy;
    }
    private static int[] prefix(int[] xs, int n) {
        var copy = Arrays.copyOf(xs,n+1);
        copy[0] = n;
        return copy;
    }
    private int limit(int k) { return sized ? hi / Math.max(k,1) : hi; }

    // A fresh continuation consumes a child stream even for a complete prefix.
    private boolean probe(int[] xs, int extra, boolean eligible) {
        var choices = new ArrayList<>(tape(xs));
        if (extra>0) {
            var rng = root.spawn();
            var bound = BigInteger.valueOf(limit(xs[0]));
            while (extra-->0 && choices.size()<=xs[0])
                choices.add(Integers.draw(rng,BigInteger.ZERO,bound));
        }
        seen.add(choices);
        return evaluate(choices,"shrink",eligible).failure()!=null;
    }
    private void attempt(int[] xs, boolean eligible) {
        if (!seen.contains(tape(xs))) probe(xs,0,eligible);
    }
    private static int[] repeats(int[] xs) {
        return Arrays.stream(xs).distinct().filter(x -> x!=0 && Arrays.stream(xs).filter(y -> y==x).count()>1).toArray();
    }

    private void empty(int n) {
        if (n>10) {
            // Inspect small alternatives, then reduce equal elements together.
            for (int i=1;i<=n;i++)
                if (initial[i]>0 && initial[i]<=10) attempt(with(initial,i,0),false);
            var best = initial.clone();
            for (int x : repeats(initial)) {
                if (x==n) break;
                for (int i=1;i<=n;i++) if (best[i]==x) best[i]=0;
                attempt(best,true);
            }
            attempt(zeros(0),true);
        }
        for (int round=0;round<(n>10 ? 2 : 1);round++) {
            if (hi>0) probe(new int[]{1},16,false);
            if (hi>1) probe(new int[]{hi},16,false);
            for (int pass=0;pass<6;pass++)
                for (int k=2;k<Math.min(hi,6);k++)
                    if (k!=n) probe(new int[]{k},0,false);
        }
    }

    private void many(int[] best, int m) {
        int bound = limit(m);
        boolean changed;
        do {
            changed=false;
            for (int x : repeats(best)) {
                if (x==m) {
                    for (int k : new int[]{m/2,m-2,m-1}) {
                        var xs=prefix(best,k);
                        for (int i=1;i<=k;i++) if (xs[i]==m) xs[i]=k;
                        attempt(xs,false);
                    }
                }
                if (Arrays.stream(best,1,best.length).filter(y -> y==x).count()<2) continue;
                for (int i=1;i<=m;i++) if (best[i]==x) best[i]=0;
                attempt(best,true);
                changed=true;
            }
        } while (changed);
        for (int i=1;i<=m;i++) {
            best[i]=0;
            attempt(best,true);
        }
        // A completed tape with this prefix already predicts the overrun.
        for (int i=Math.max(1,m-8);i<m;i++) {
            var xs=Arrays.copyOf(zeros(m-1),i+1);
            var key=tape(xs);
            if (seen.stream().noneMatch(t -> t.size()>=key.size() && t.subList(0,key.size()).equals(key)))
                attempt(xs,false);
        }
        for (int k : new int[]{1,m-Integer.highestOneBit(m),m/2,m/3,m/5,m/7,m/10,m-2,m-1})
            if (k>0) attempt(zeros(k),false);
        // Delete a suffix and redistribute part of the count to a later choice.
        for (int i=0;i<Math.min(8,m);i++)
            for (int k=m/2;k<m;k=Math.max(k+1,(k+m)/2)) {
                if (i==0) attempt(zeros(k),false);
                else if (i<=k && m-k<=bound) attempt(with(zeros(k),i,m-k),false);
            }
        for (int i=1;i<Math.min(m,4);i++)
            for (int x : new int[]{2,4,3,7,8,bound})
                if (x<=bound) attempt(with(zeros(m-1),i,x),false);
    }

    private void sweep(int m, boolean changed, int[] base) {
        int bound=limit(m);
        int start=m==1 ? base[1]+1 : 1;
        for (int round=0;round<(changed ? 2 : 1);round++) {
            if (m<hi) probe(with(base,0,m+1),16,false);
            if (m+1<hi) probe(with(base,0,hi),16,false);
            for (int i=1;i<=m;i++)
                for (int x : new int[]{Math.min(start,bound),bound}) {
                    var xs=with(base,i,x);
                    if (!seen.contains(tape(xs))) probe(xs,16,false);
                }
            for (int pass=0;pass<6;pass++) {
                for (int d=1;d<=5;d++) {
                    int k=m+d;
                    if (k<=hi) {
                        if (d!=1 && k!=hi && (k!=initial[0] || changed)) probe(with(base,0,k),0,false);
                        if (limit(k)!=bound)
                            for (int j=0;j<5;j++) probe(new int[]{k},m,false);
                    }
                    if (m>=3 && d<m) attempt(zeros(m-d),false);
                }
                for (int i=1;i<=m;i++)
                    for (int x=start;x<=Math.min(start+4,bound);x++) attempt(with(base,i,x),false);
            }
        }
    }

    RunReport run() {
        for (int i=0;i<5;i++)
            if (evaluate(tape(initial),"unreported",false).failure()==null) return flaky();
        int n=initial[0], m=0;
        var base=zeros(0);
        if (n==0 || n>10 || probe(zeros(0),0,false)) empty(n);
        else {
            if (hi>10) throw new InvalidArgument("Positive minimum requires maximum <= 10");
            for (m=1;m<n;m++) {
                if (probe(prefix(initial,m),0,true)) break;
                for (int j=0;j<3;j++) probe(new int[]{m},16,false);
            }
            var best=prefix(initial,m);
            // many() reduces best in place. Compare against the original prefix.
            var original=best.clone();
            base=zeros(m);
            if (m==1 && best[1]>0) {
                if (!probe(base,0,false)) {
                    int x=best[1];
                    if (x>1 && x!=n)
                        for (int j=0;j<2;j++) probe(new int[]{x},0,false);
                    base=new int[]{1,1};
                    if (x>1) attempt(base,true);
                }
            } else for (int i=1;i<=m;i++) attempt(with(best,i,0),false);
            if (m==2) {
                if (best[1]==2) attempt(new int[]{1,1},false);
                if (best[1]!=0 && best[2]!=0) attempt(zeros(2),true);
                for (int x : new int[]{0,1,2,4,3,7,8,limit(2)})
                    if (x<=limit(2)) attempt(new int[]{1,x},false);
            } else if (m>=3) many(best,m);
            sweep(m,!Arrays.equals(base,original),base);
        }
        var last=evaluate(tape(base),"final",false);
        if (last.failure()==null) return flaky();
        return Hegel.failed(last.tc(),last.failure(),stats(),Tape.encode(last.tc().choices));
    }
}
