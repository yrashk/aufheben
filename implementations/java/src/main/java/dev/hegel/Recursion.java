package dev.hegel;

import java.util.ArrayDeque;

/** Per-draw size model. Completed branches inform the next attempt's arity. */
final class Recursion {
    private static final double GROW = .95;
    private final long depthLimit, leafLimit, target;
    private long leaves, branches, children;
    private int retries, reprices;
    private double initial;
    private final ArrayDeque<Branch> path = new ArrayDeque<>();

    private static final class Branch {
        final long depth;
        long children;
        Branch(long depth) { this.depth = depth; }
    }

    Recursion(TestCase tc, long depth, long maximum) {
        if (depth<0 || maximum<1) throw new IllegalArgumentException("Invalid recursion limits");
        depthLimit = depth;
        leafLimit = maximum;
        target = maximum>=2 && tc.generateBoolean(.75) ? tc.uniformTarget(maximum) : 1;
        initial = price(false);
    }

    private long goal() { return Math.max(1,target >> retries); }
    private double arity() { return (.5+children)/(.25+branches); }

    private double price(boolean tail) {
        double k = Math.max(1,arity()+retries);
        double budget = tail ? 2 : Math.clamp(goal(),2L,1L<<32);
        return Math.min(GROW,(budget-1)/(budget*k-1));
    }

    private record Profile(int boundary, double middle, double reachable) {}

    // Interpolate one transition level between rapid growth and the tail.
    private Profile profile(double tail) {
        if (depthLimit==0) return new Profile(0,tail,1);
        double k = arity(), goal = goal();
        double lo = (1-tail)/(1-tail*k), hi = (1-GROW)+GROW*k*lo;
        int n = 0;
        while (hi<goal && n<Math.min(depthLimit,4096)) {
            double next = (1-GROW)+GROW*k*hi;
            if (next-hi<1e-9) break;
            lo = hi;
            hi = next;
            n++;
        }
        if (hi<=goal) return new Profile(n,GROW,hi);
        if (lo>=goal) return new Profile(n,tail,lo);
        return new Profile(n,tail+(GROW-tail)*((goal-lo)/(hi-lo)),goal);
    }

    private void close(long depth) {
        while (!path.isEmpty() && path.peek().depth>=depth) {
            children += path.pop().children;
            branches++;
        }
    }

    boolean branch(TestCase tc, long depth) {
        close(depth);
        if (!path.isEmpty()) path.peek().children++;
        double q = 0;
        if (depth<depthLimit) {
            if (goal()==1) q = price(false);
            else {
                double tail = price(true);
                Profile p = profile(tail);
                q = depth<p.boundary() ? GROW : depth==p.boundary() ? p.middle() : tail;
            }
        }
        if (q==0) {
            tc.forcedTreeStop(q);
            return false;
        }
        if (!tc.generateBoolean(q)) return false;
        path.push(new Branch(depth));
        return true;
    }

    boolean leaf() {
        if (leaves>=leafLimit) return false;
        leaves++;
        return true;
    }

    void retry() {
        path.clear();
        leaves = 0;
        if (++retries>=9) throw new AssumeRejected();
        initial = price(false);
    }

    boolean finish(TestCase tc) {
        close(0);
        boolean again = goal()==1 ? price(false)-initial>.05 :
            leaves*2<goal() && goal()<=2*profile(0).reachable();
        if (!tc.retryDecision(again,reprices>=2)) return true;
        reprices++;
        leaves = 0;
        initial = price(false);
        return false;
    }
}
