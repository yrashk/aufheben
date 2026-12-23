# More examples

## Can two items fit under a limit of 256?

A recording starts with a count of two, followed by 1 and 128. Suppose
your property claims the list always has fewer than two items. Replay
the failure and print every draw, including the count.

```java
String saved = "AXicY2YAAi5GIMEEoRgZuJiAVAMDAANiAKk=";
var report = Hegel.run(tc -> {
    var xs = tc.drawCounted(256, true);
    if (xs.size() >= 2) throw new AssertionError();
}, new Settings().reproduceFailure(saved));
System.out.println(report.failures().getFirst().draws().values());
```

Expect `[2, 1, 128]`. Sizing gives each item a limit of 256 ÷ 2 = 128.
Change 256 to 255. The limit rounds down to 127, so the last item no
longer fits and replay throws `DidNotReproduceException`. Keep 255 and
turn sizing off to reproduce the original failure again.

Replay accepts a maximum up to `Integer.MAX_VALUE`. It reads the actual
count from the recording and checks that enough choices remain.
Generating new cases still requires a maximum of 65 or less.

## Child streams

`tc.branch()` splits off a child with independent random state and
the parent's sampling parameters. Child draws appear in the shared log
in callback order. Each child occupies one position on the parent's
tape, even if another stream draws first.

```java
Hegel.test(tc -> {
    var child = tc.branch().branch();
    var x = child.draw(bigIntegers().min(java.math.BigInteger.ZERO)
        .max(java.math.BigInteger.valueOf(100)));
    if (x.intValueExact() >= 17) throw new AssertionError();
}, new Settings().seed(5).testCases(80));
```

The [native tests](../src/test/java/dev/hegel/BranchTest.java) check that
this shrinks to 17, fails again on replay, and stops failing at 18.
Use `tc.disableBranchShrinking()` on the root to run interleaved
schedules without reduction. Nested shrinking supports one or two integer draws at the end of a
chain, or two siblings created before drawing one integer from each.
The sibling callback can draw in either order. Pairs share their
bounds, except that zero-based ranges may have different ceilings.
Each endpoint must be within 2⁶⁰ of the nearest in-range value to zero
for pair reduction. Arbitrary branching reductions remain open.
These examples run sequentially.

## When does an empty packet fail?

Try the meter example again with `"shrink":true`, `"fail_at":0`,
`"fail_through":13` and `"multiple_of":13`. The first packet still
contains **7, 3, 3**. Its total is 13. The reducer can remove every
reading because zero also passes the filter and falls inside the
failure window. The final draw `[0]` records just the count.
