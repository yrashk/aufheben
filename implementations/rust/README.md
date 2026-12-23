# Native Rust property testing

## Build an ordered pair

Use the first integer as the inclusive minimum for the next draw. This
guarantees ordering without throwing away cases.

[Reproduce](#reproduce)

```rust
use hegel::{TestCase, generators as gs};

#[hegel::test]
fn ordered(tc: TestCase) {
    let x = tc.draw(gs::integers::<i64>());
    let y = tc.draw(gs::integers::<i64>().min_value(x));
    assert!(x <= y);
}
```

### What to expect

Run the test with Cargo. Change `<=` to `<` and the simplest pair, two zeros,
exposes the difference.

---

**From scratch.** This frontend independently implements part of an existing API.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

The local `hegeltest` package exports `hegel`. It implements the random
stream, generation, callback runner and failure tapes in Rust without
hegeltest-c or libhegel. The [original frontend](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/rust)
is a separate baseline. Two tests in [distributions.rs](tests/distributions.rs)
adapt its distribution checks, omitting database and health settings.
See [upstream MIT notice](LICENSE.hegel).

Use `Hegel::new(body).settings(Settings::new().seed(Some(37)).test_cases(100)).run()`
to pin a stream. Supports Booleans, weighted Booleans, signed and unsigned
integers through 64 bits, map, draw, draw_silent and assume. The
[tests](tests/native.rs) show the local `failure_blob()` extension and
`reproduce_failure` on a panicking property. Replay needs unwinding enabled.
The worker accepts nested tuples, branches, bounded sequences and affine maps. List, integer, affine
and counted replays require a failure threshold. For unconditional tape campaigns
using other generator types, an absent threshold models a failure.

For explicit replay, the local `TestCase::replay_integer` extension
uses Dashu integers to read older signed and unsigned fixed widths and
arbitrary-width tag 10 fields. The worker uses this for plain integer
fields. For generation, use the local inclusive `gs::big_integers(lo, hi)`
with `hegel::IBig` bounds. The sampler uses machine arithmetic where
possible and samples arbitrary-width magnitudes beyond signed 128 bits.

Scalar shrinking translates one-sided intervals toward zero while keeping
their sign. Every replay restores the full offset. Both translated endpoints
must fit in magnitude in a u64. Outside that range the runner propagates the
original panic without shrinking. Affine maps and bounded vectors retain
their machine integer bounds. See the [wide checks](../../properties/README.md#filtered-wide-integers).

A failure drawing one integer enters five confirmation calls, then
the reducer replays the property with candidate choices and propagates
the final panic payload. The reducer uses signed distance from the simplest
permitted integer, remembers attempted choices and distinguishes probes
from improvements. `TestCase::phase()` and `eligible()` are local extensions.
Rejection uses the early filter check and exhaustion limit.
`Settings::suppress_filter(true)` disables the early check.

Use `gs::vecs(elements).min_size(n).max_size(n)` for fixed-length vectors.
The [pair reducer](src/shrink/pair.rs) supports two integer choices with
equal bounds starting at zero. The tested predicates fail on a positive
sum threshold. Generation duplicates compatible integer spans after ten
valid cases. See [fixed-pair commands](../../properties/README.md#fixed-pair-sum).

Use `gs::vecs(elements).min_size(a).max_size(b)` with an explicit maximum
for bounded vectors. The [vector reducer](src/shrink/list.rs) handles
one variable integer vector with element bounds 0…hi and a sum
threshold. The tests cover minimum lengths from zero through five. It
replays interrupted cuts, ranks deletion and duplicate
passes by their success and probes longer vectors on fresh child streams.
The [tests](tests/native.rs) check 32 minima and exact replay, incompatible
forced flags and stream advancement when all mutations are duplicates.
See [F71](https://yrashk.com/aufheben/findings.html#F71)
for the coordinated reductions. Interacting vectors remain outside the tested scope.
See the [vector campaigns](../../properties/README.md#duplicate-vector-mutations).

Other multi-choice and Boolean failures may propagate immediately. General dependent shrinking,
multiple failure identities, database, complete health checks, observability,
macro options, unbounded integers, float shrinking, unbounded collections and the remaining
frontend API are open. The verifier checks complete supported traces and
separately replays every supported failure.

## Reproduce

Tested with rustc 1.100.1. From this directory with Cargo's default target path
and the [oracle environment](../../properties/README.md) for live comparisons, run

```bash
cargo test --locked
cargo run --locked --bin check -- ../../fixtures
cd ../../properties
worker=../implementations/rust/target/debug/check
python -S mixed_campaign.py --offline reports/mixed-integer-tapes.json --worker "$worker"
families=(--family boolean --family weighted --family probability-edges --family probability-neighbors --family probability-mantissa --family probability-half --family integer --family wide --family unsigned64 --family integer-edges --family integer-tails --family integer-landmarks --family integer-upper-seam)
python recheck.py reports/{cpp-booleans,cpp-integers,integer-edges-before,integer-edges,integer-landmarks,integer-tails-before,integer-tails,unsigned64}.json "${families[@]}" --worker "$worker"
python differential.py "${families[@]}" --cases 96 --vary-budget --seed 1783592179339704412 --out /tmp/rust-scalars.json --worker "$worker"
python recheck.py reports/{rust-shrink,rust-filter,shifted-window}.json --worker "$worker"
python recheck.py reports/{crossing-window-before,crossing-window,descending-map,divisible-before,java-mapped-window,negative-window-before,negative-window,offset-threshold-before,offset-threshold,sparse-threshold,unsigned-threshold-before,unsigned-threshold}.json --family threshold --family even --family window --family divisible --family divisible-window --family sparse-threshold --family unsigned-threshold --family offset-threshold --family negative-window --family crossing-window --family mapped --family mapped-even --family descending-map --family mapped-window --worker "$worker"
python differential.py --family threshold --family even --family window --family divisible --family divisible-window --family sparse-threshold --family unsigned-threshold --family offset-threshold --family negative-window --family crossing-window --family mapped --family mapped-even --family descending-map --family mapped-window --cases 64 --vary-budget --seed 12919426278302856115 --out /tmp/rust-shrink.json --worker "$worker"
python differential.py --family exhausted --family sparse --cases 64 --vary-budget --seed 17439581272199791128 --out /tmp/rust-filter.json --worker "$worker"
# Negative control expects a nonzero exit and reduced discrepancies.
python differential.py --control --family integer --cases 16 --vary-budget --seed 4628297716282153373 --out /tmp/rust-control.json --worker "$worker"
```

For the tail regression see [F57](https://yrashk.com/aufheben/findings.html#F57).

## Dependent integer draws

The worker draws two endpoints, then draws within their inclusive range.
The same property works with a small interval far from zero. Here the
endpoints are at most 32 apart, but both need more than 256 bits.

```rust
use hegel::{IBig, TestCase, generators as gs};

#[hegel::test]
fn point_between(tc: TestCase) {
    let base = IBig::ONE << 258usize;
    let endpoints = gs::big_integers(base.clone(), &base + IBig::from(32));
    let a = tc.draw(&endpoints);
    let b = tc.draw(&endpoints);
    let (lo, hi) = if a <= b { (&a, &b) } else { (&b, &a) };
    let x = tc.dependent_big_integer(lo.clone(), hi.clone());
    assert!(lo <= &x && &x <= hi);
}
```

With seed 42, the tenth callback draws offsets 17, 20 and 17 from
the base. The next callback copies the second endpoint onto the first.
Only offset 20 now fits, so the result is 20, 20 and 20. Both Rust
frontends run the [same tests](tests/wide_dependent.rs) at three
different offsets, including 2¹⁰²⁴.

The [sampling campaign](../../properties/README.md#dependent-sampling-cutoff)
matched 472 generated cases and one reduction, including changes to the
interval during mutation. General dependent shrinking remains open.
The frozen verifier completed 679 runs, 23,402 callbacks and 198 replays,
with 60 runs skipped.

## Structural collections and binary trees

Both Rust frontends provide native `TestCase` methods for grouping choices
with `span`, retrying with `filtered`, retaining distinct draws with
`unique` and picking positions without replacement with `select_map`.
A three-miss filter interrupts generation before the property receives
the value. A required duplicate retry remains on the replay tape.

```rust
use hegel::{Hegel, Settings};
Hegel::new(|tc| {
    let leaves = tc.binary_tree(6, 12, || {
        let _value = tc.integer(-3, 2);
        1usize
    }, |left, right| left + right);
    assert!((1..=12).contains(&leaves));
}).settings(Settings::new().seed(Some(17)).test_cases(64)).run();
```

The two callbacks construct a leaf and combine two subtrees respectively.
Branches are visited left to right. A leaf overflow abandons the current
attempt. The runner halves the target for the next attempt and interrupts
after nine unsuccessful attempts. The maximum supported depth is 64.
The worker caps tree leaves at 4,096 and list sizes at 1,024. Tree
generation and replay are covered. General tree shrinking remains open.

From `properties/`, with both Rust packages built using their default
Cargo target directories, the pinned oracle and Racket on PATH, run in Bash

```bash
b=../implementations
w=$b/rust/target/debug/check
ad=$b/rust/adapted/target/debug/check-adapted
python differential.py --family product --family records --family nested --family nested-limits --family nested-alias-paths --family branch --family alias-branches --family mixed-records --family set --family unique --family unique-pressure --family unique-precision --family flags --family palette --cases 96 --vary-budget --seed 1451831 --out /tmp/r183a.json --worker "$w"
python differential.py --family permutation --family subsequence --family repeated-populations --family flatmap --family dict --family dict-capacity --family filter --family filter-boundaries --family discard --cases 96 --vary-budget --seed 1451832 --out /tmp/r183b.json --worker "$ad"
python recheck.py /tmp/r183a.json /tmp/r183b.json reports/{lean-spans-before,swift-nested-before,java-nested-limits,unique-pressure,clojure-flatmap-before,cpp-dict-before,java-dict-capacity,repeated-populations,zig-filter-before}.json --worker "$w" --worker "$ad" --worker "racket $b/racket/worker.rkt"
python recheck.py reports/{erlang-sum-before,elixir-list-before,elixir-deletion-before,sum-continuation-before,sum-required-triples-before,sum-pairs-before,sum-triplets-fresh,java-sums-fixed,java-sum-bytes,fixed-pair-wide}.json --replay --check-fixed --worker "$w" --worker "$ad"
python differential.py --family tree --family tree-budgets --family tree-capacity --family tree-limits --cases 96 --vary-budget --seed 1451833 --out /tmp/r183t.json --worker "$w"
python recheck.py reports/{trees,tree-budgets,java-tree-capacity,java-trees,csharp-tree,fsharp-trees,ruby-tree,typescript-trees}.json --worker "$w" --worker "$ad"
# Intentionally corrupt discarded tree attempts. Expect a nonzero exit.
python differential.py --family tree-budgets --family tree-limits --control --budget 16 --cases 24 --seed 1451834 --out /tmp/r183tc.json --worker "$ad"
python recheck.py /tmp/r183a.json /tmp/r183b.json /tmp/r183tc.json --worker "$w" --worker "$ad"
```

Both Rust paths and Racket matched 3,796 generated collection cases
and 13 reductions. Each Rust path matched 1,308 sum cases, 12 reductions,
906 independent replays and 906 changed predicates. Both matched 1,226
historical tree cases. The final recheck matched 2,256 inputs and two
reductions with corruption disabled. See the
[tree checks](../../properties/README.md#binary-tree-attempts) for the
15-path comparison.

## Required integer vector elements

A positive minimum forces the initial continuation flags. A failed
variable vector requiring three or more elements now goes through the
same five confirmation calls as shorter vectors. The shared
[regression test](tests/collections.rs) checks all three reduced cases
from [F159](https://yrashk.com/aufheben/findings.html#F159) and
[F160](https://yrashk.com/aufheben/findings.html#F160). It records the
partial choices on callbacks 37–39 before propagating the interrupted
draw, then replays the final failure with its own blob.

After building both workers as described in each guide, run from
`properties/` with the pinned oracle.

```bash
w=../implementations/rust/target/debug/check
a=../implementations/rust/adapted/target/debug/check-adapted
python list_minima.py --worker "$w" --seed 1451873 --cases 64 --out /tmp/rust-list-minima.json
python recheck.py reports/{list-minima-before,ruby-list-minima-before}.json /tmp/rust-list-minima.json --worker "$w" --worker "$a" --replay --check-fixed
```

Each worker matched 136 generated programs and three reductions, with
139 independent replays and 139 raised thresholds. For minima of three
to five the probes cover sums where a single nonzero element suffices.
[Higher thresholds](../../properties/README.md#sums-requiring-several-nonzero-elements)
exercise two to five nonzero values. Arbitrarily nested reductions remain open.

Both paths additionally matched the 528 varied-budget programs from
the [sum campaign](../../properties/README.md#required-list-elements-and-repeated-choices),
including 356 independent replays and 356 raised thresholds each.
Recheck its generated file with
`python recheck.py /tmp/sf187.json --worker "$w" --worker "$a" --replay --check-fixed`.

## List ordering and replay

Both workers trace the [same scheduling regression](src/bin/check.rs).
With seed 1451900 and a budget of three, draw three to five integers
between zero and three. Fail at a sum of nine. After an accepted
deletion the worker tries `[3, 0, 3]` before `[1, 1, 1]`. The test
checks all six intervening probes including those endpoints, the
198-call history length and the final `[3, 3, 3]`. Raising the threshold
to ten yields a passing replay with the original choices. A caller of
`Hegel::reproduce_failure` still gets a reproduction error.

From `properties/` with Bash, the pinned reference and the two worker
paths above, run the [strict checks](../../properties/README.md#strict-list-replay-after-a-threshold-change).
Generate `/tmp/after190.json` as described in the
[list order checks](../../properties/README.md#list-order-checks-after-the-scheduler-change).

```bash
paths=(--worker "$w" --worker "$a")
python list_replay.py "${paths[@]}"
python recheck.py reports/{list-multiple-high-before,list-minima-extra,list-extra-boundary}.json --replay-only --check-fixed "${paths[@]}"
python recheck.py reports/{list-multiple-high-before,list-minima-extra,list-extra-boundary,list-minima-before,ruby-list-minima-before,list-minima-multiple}.json /tmp/after190.json --replay --check-fixed "${paths[@]}"
```

With rustc 1.100.1 and libhegel 0.53.8 as the reference, each worker
passed seven focused checks. The strict replay run matched 55 failures
and 55 changed thresholds, skipping 59 nonfailures. The wider run
matched all 260 generated histories, four reductions and one witness,
including 200 independent replays and 200 predicate changes per worker.
These runs overlap and cover a bounded set of list sums.

### Integer replay after a predicate change

Both workers expose a completed integer callback when a new `fail_at`
or `fail_through` excludes the saved value. Only the verdict changes.
The event still reports the drawn integer and its choice, and the blob
contains the consumed tape. An invalid tape, rejected draw or missing
threshold returns an error. Public failure replay still requires a failure.

The [wide integer sample](../../properties/reports/signed-wide.json)
contains 77 failures and 35 nonfailures. Each worker matched 77 original
replays and 77 changed predicates using `recheck.py` with
`--replay-only --check-fixed`.

### Counted sequences

The local `draw_counted` extension draws a count and returns that many
integers. With sizing enabled the element bound is the maximum divided
by the count, rounded down. A zero count draws no elements.

```rust
use hegel::{Hegel, Settings, TestCase};

Hegel::new(|tc: TestCase| {
    let xs = tc.draw_counted(6, true);
    tc.assume(xs.len() % 3 == 0);
    assert!(xs.is_empty());
}).settings(Settings::new().seed(Some(55)).test_cases(32)).run();
```

This example deliberately panics. The reduced counterexample contains
three zeros. Use one counted sequence and a count-only verdict. Generation
supports maxima through 65. Shrinking a positive minimum requires a
maximum through ten. Both frontends compile the [same tests](src/bin/check.rs)
against their own public runners.

### How much can the third reading use?

Replay a saved count of three followed by the readings 5, 9 and 28.
The shared limit is 84. Divide it by three to get **28 per reading**.
The count on the recording determines how much space replay needs.
The limit determines whether each recorded value is legal.

From this directory, run the worker and paste this line into its input.
Press Ctrl-D when finished.

```sh
cargo run --locked --bin check
```

```json
{"op":"replay","program":{"kind":"counted","lo":0,"hi":84,"sized":true,"fail_at":3},"blob":"AXicY2EAAi5GIMEMoVghFCeEkgEABGMAXg=="}
```

| Change | What to look for |
| --- | --- |
| Original request | `draws` is `[3, 5, 9, 28]`. The count reaches three, so the verdict is `fail`. |
| Raise `fail_at` to 4 | The same recording passes. All four choices stay the same. |
| Lower `hi` to 83 | Replay rejects the last reading. Each reading can now reach only 27. |

Both Rust frontends accept a replay maximum that fits the host's
`usize` and the worker's unsigned 64-bit input field. They check that
the recording contains enough choices before allocating the suffix.
The generation limit remains 65.

## Addresses and UUIDs

Use `tc.ipv4()` and `tc.ipv6()` for standard library address values.
`tc.ipv4_in(Ipv4Addr::new(192, 0, 2, 0), 24)` includes both endpoints
and requires a canonical network. `tc.uuid_bytes(Some(4), false)` returns
16 network-order bytes. Versions 1 through 5 set the version and variant
bits. Only an unversioned draw can opt into the nil branch, with
`tc.uuid_bytes(None, true)`. These checks cover generation only.

### Byte strings and Unicode

`tc.binary(1, 256)` produces a byte vector. `tc.text(2, 6, Some("a🙂"))`
counts Unicode scalars, with `None` admitting the full scalar range.
`tc.character(65, 90, "ascii", "", "Q")` omits Q. The last two arguments
include and exclude individual scalars.

Both Rust paths verified 707 runs, 24,237 callbacks and 198 replays with
32 skips. The independent worker matched 480 fresh programs across ten
families at seed 1452055. General text shrinking remains unverified.

### Floating-point draws

`tc.float(32, -1.0, 1.0)` returns a binary32 draw widened to `f64`.
Use width 64 for binary64 and infinite endpoints for open bounds.
The choice records the original binary64 bits, including the sign of zero
and the NaN payload. Reproduction uses those bits before projecting to
the requested width. Binary32 bounds must be exactly representable.

On rustc 1.100.1 both Rust paths verified 739 runs, 25,261 callbacks
and 198 replays with no skips. With varied budgets, the independent
worker matched 864 fresh float programs at seed 1452061 and the
adaptation matched 576 at 1452063. Both passed 101 mixed replay
programs at 1452062. General float shrinking remains open.

## Child streams

Calling `tc.clone()` reserves a child on the parent tape. It consumes
four words to seed a stream with the parent's weights. Subsequent draws
can interleave. Each child has a separate lock, and child spans are
relative to its own choices. The adapted API wraps the native child
in an owned handle. Both workers use the same Rust engine.

Run `cargo test --locked --test child` in this directory and again
in `adapted/`. The same property on both frontends shrinks a grandchild
integer to 17, reproduces its failure and rejects that tape when the
threshold changes to 18. The reducer handles integer leaves, pairs
and sibling integers. The broader interleaving campaign disables
shrinking. Arbitrary clone trees are outside this reducer's scope.

A reduced interleaving at seed `1363374988791113145` first disagreed
on callback 18. Create one child, draw two integers in `0..=1` and two
Booleans on the parent, then draw another integer on the child. The worker
had registered only the primitive span of each parent integer. Restoring
the generator span as well makes the copy pass select the same group as
the reference. Both workers now draw `[0, 0, true, false, 0]` on that call.

### Open floating-point endpoints

In a float program, `lo_open` and `hi_open` exclude their respective
bounds. Both default to false. The worker steps inward at the requested
width before deriving the minimum nonzero magnitude. This example
leaves a single value, the smallest positive binary32 subnormal.

```json
{"seed":1,"budget":1,"program":{"kind":"float","width":32,"lo":-0.0,"lo_open":true,"hi":2.802596928649634e-45,"hi_open":true}}
```

## Which readings enter the total?

A packet holds `[2, 1, 33, 66]`. The first number requests two readings.
The meter therefore reports **1 + 33 = 34**. The spare 66 stays unread.
Run this after building the worker to move the alarm threshold by one.
For the adaptation, use `adapted/target/debug/check-adapted`.

```sh
for floor in 34 35; do
  printf '{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":66,"sized":true,"multiple_of":17,"fail_at":%s},"blob":"AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw=="}\n' "$floor" |
    target/debug/check | grep -o '"verdict":"[a-z]*"'
done
```

Expect `fail` at 34 and `pass` at 35. Both runs admit the total because
34 is divisible by 17. Change the divisor to 3 and remove the `grep`
pipeline to see the rejection error.

## Can the same packet trip the alarm?

Set an alarm at 13 and give each reading a limit of 10. Then share
the same limit across the whole packet. Use the same seed both times.

```sh
for shared in false true; do
  printf '{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":%s,"fail_at":13,"shrink":false}}\n' "$shared" |
    target/debug/check | grep -o '"draws":\[[0-9,]*\]\|"status":"[a-z]*"' | awk '!seen[$0]++'
done
```

The first run fails with `[3,7,3,3]`. The readings sum to exactly 13.
With the shared limit each of three readings can reach at most 3.
This time `[3,2,1,1]` passes. Set `shrink` to `false` explicitly to
keep the first failure unchanged.

## What if an empty packet fails?

Lower the alarm threshold to zero. The same readings still fail, but
so does a packet with no readings. Ask the runner to shrink it.

```sh
printf '%s\n' '{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":0,"shrink":true}}' |
  target/debug/check | grep -o '"draws":\[[0-9,]*\]' | sed -n '1p;$p'
```

The first draw is `[3,7,3,3]`. The last is `[0]`, the count alone.
Its total is zero.

## Which reading keeps the alarm on?

Raise the threshold to one. This time the empty packet passes.
Look for the first shorter packet that still fails.

```sh
printf '%s\n' '{"seed":38,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":1,"shrink":true}}' |
  target/debug/check | sed 's/^.*"trace":\[//' | grep -o '"draws":\[[0-9,]*\]' | awk '!seen[$0]++' | head -4
```

The runner starts from `[3,1,10,4]`. It tries `[0]`, keeps `[1,1]`,
then tries `[1,0]`. The last attempt passes. The smallest failure is
one reading of one.

Change the seed to `275` and replace `awk` and `head` with
`sed -n '7,12p'` to see the first six shrink attempts. From
`[3,7,3,3]`, the runner keeps `[1,7]`. The packet `[1,0]` passes.
It tries seven twice as a count, but neither attempt supplies any
readings. Both stop with `interrupted`. Lowering the reading to one
gives the same smallest failure, `[1,1]`. A failing packet whose first
reading is zero still falls outside this search.
