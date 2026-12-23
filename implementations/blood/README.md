# Blood

## Square an even number

Draw integers from −255 through 255. Reject odd values, then test whether the
square is divisible by four.

Run [the example](example.blood) from this directory with
`blood test -k square`.

[Running the test](#running-the-test)

```blood
namespace hegel

test "the square of an even integer is divisible by four" {
    let integers = Integers { low: -255, high: 255 }
    let result = integers.check(Settings { seed: 42, budget: 128 }) { x =>
        if x%2 != 0 { Verdict.Reject }
        else if (x*x)%4 == 0 { Verdict.Pass }
        else { Verdict.Fail }
    }
    let .Some(report) = result else {
        assert false
        return
    }
    assert report.status == .Pass
}
```

### What to expect

The test expects a passing report. Change the divisor to eight and try an even
number such as 2. Its square is 4.

---

## Running the test

This test checks that the square of every even integer in the sample
is divisible by four. Put it in a `.blood` file in the `hegel` package.
The [runnable example](example.blood) is already in this directory.

Run both square examples with [Blood 0.0.19](https://github.com/anomalyco/blood/releases/tag/v0.0.19)
from the repository root.

```sh
cd implementations/blood
blood test -k square
```

`Reject` skips odd inputs. Each `Pass` counts toward the budget of
128 accepted inputs. A `Fail` starts shrinking. Seed 42 makes the run
repeatable. The test checks the report explicitly so a missing report
or an exhausted filter cannot silently pass.

## Shrink and replay a counterexample

Change the divisor to eight and use nonnegative inputs. The smallest
counterexample is 2 because its square is 4. This second test passes
only if the runner finds 2, reproduces the failure from the saved
blob and stops reproducing it when the divisor returns to four.

```blood
fn divisible_by_eight(x: i64) -> Verdict {
    if x%2 != 0 { return .Reject }
    if (x*x)%8 == 0 { return .Pass }
    .Fail
}

test "shrink and replay a square counterexample" {
    let integers = Integers { low: 0, high: 255 }
    let result = integers.check(Settings { seed: 42, budget: 128 }, divisible_by_eight)
    let .Some(report) = result else {
        assert false
        return
    }
    assert report.status == .Fail
    let last = report.trace[report.trace.len()-1]
    assert last.phase == .Final && last.draw == 2
    assert integers.replay(report.blob, divisible_by_eight).is_some()
    let repaired = integers.replay(report.blob) { x =>
        if (x*x)%4 == 0 { Verdict.Pass } else { Verdict.Fail }
    }
    assert repaired.is_none()
}
```

## Generate bytes and Unicode text

`Sized.prepare` builds a reusable alphabet and edge cases. Text lengths count
Unicode scalars. For example, a rocket occupies one position in this draw.

```blood
test "text length counts Unicode scalars" {
    let spec = Sized { minimum: 1, maximum: 8, low: 1, high: 0, include: "β🚀" }
    let .Some(g) = spec.prepare() else {
        assert false
        return
    }
    let root = Stream.new(42)
    let stream = root.child(false)
    let value = g.draw(mut stream)
    let text = as_text(value)
    assert std.text.char_count(text) == value.len()
}
```

The empty range `low: 1, high: 0` restricts the alphabet to the included
characters. Omitting both bounds allows every Unicode scalar except explicit
exclusions. Set `bytes_only: true` to draw bytes instead. Both modes return
a vector of unsigned 32-bit values. Use `g.blob(value)` and `g.replay(blob)`
to round-trip a single choice. The current size limit is 1,024 bytes or
scalars. Shrinking sized choices remains open.

## Build the worker

Build with [Blood v0.0.19](https://github.com/anomalyco/blood/releases/tag/v0.0.19). The Linux x86-64 release used here has SHA-256 `1ed9c1a22f26a5de04901a0cd2ac4e5dc86fc74dc1151231d30cc01f88a1b9c8`. Blood reports compiler `5e13f0cd`. Tests ran on x86-64 Linux with Clang 21.0.0.

```sh
blood check
blood test
blood build --dev -o worker
printf '%s\n' '{"program":{"kind":"integer","lo":-5,"hi":6},"budget":2,"seed":1}' | ./worker
```

The first call in this example draws zero, and the second draws one. The stream API also works without the worker.

```blood
let root = hegel.Stream.new(1)
let s = root.child(false)
let x = s.integer(-5,6)
let y = s.integer(x,6)
assert x <= y
```

Blood's built-in property runner supplies seeds and test domains through `std.Tape`. The Hegel sampler maintains its own state.

For an affine generator, set `scale` and `offset` on `Integers`. The predicate receives the mapped draw while the tape stores the raw choice. A stable failure triggers five confirmation calls, then shrink attempts and a final call. `check` returns `.None` for invalid bounds, a zero budget, overflow in the projection, a failure interval wider than 2⁶³ − 6, or a failure that disappears during confirmation or final replay.

Blood tests cover deterministic draws, dependent bounds, scalar shrinking, affine projections, signed integer encoding, exact replay, binary and Unicode generation and changed predicates. Use `BLOOD_NO_VERDICT_CACHE=1 blood test --seeds 64` to run 64 cases for each seeded property on Blood’s test VM.

To replay a saved scalar failure, send the following line to the worker.

```json
{"op":"replay","program":{"kind":"integer","lo":1,"hi":4,"fail_at":3},"blob":"AAEAAAAACgEAAAAD"}
```

This returns a final failing draw of three. Raising the threshold to four invalidates the failure. The worker reports a final passing event with unchanged draws and tape, while the native `reproduce` and `Integers.replay` APIs return `.None` for a stale predicate. Scalar replay consumes a signed 64-bit value in raw or zlib envelopes, including wider legacy fields when the value fits. It checks the structure of unused records and returns only the consumed choice. General multi-choice shrinking, shrinking across intervals wider than 2⁶³ − 6, float shrinking, general recursive shrinking, arbitrary map values and database support remain open.

## Generate, shrink and replay wide integers

`WideIntegers.generate` accepts arbitrary-precision Blood `BigInt` endpoints.
The [native tests](wide_tests.blood) include the full unsigned 64-bit
domain and a two-unit window around 2¹⁰²⁴. They also compare offsets
when the same interval moves from 2¹²⁹ to 2⁴⁰⁹⁶. With
`dependent: true` each callback returns two endpoints and a third integer
between them. The derived interval can use a different sampling method
from its parents.

The worker selects this path for `integer` and `dependent` programs
whose bounds exceed the signed 64-bit range. The protocol
preserves integers with magnitude at least 2⁶³ as tagged decimal strings.
For example, the upper unsigned 64-bit endpoint is
`["integer", "18446744073709551615"]`.

For a single wide integer, use `WideIntegers.check(settings, predicate)`.
The predicate receives the original `BigInt` on every call, including
confirmation and shrinking. The reducer works with distances relative to
the bound nearest zero. An interval near 2⁵¹¹ can therefore shrink exactly
when its width fits. As with signed integers, a failing interval wider
than 2⁶³ − 6 returns `.None`. Dependent triples support generation only.

`WideIntegers.inspect` returns a final event even when a changed predicate
passes. `WideIntegers.replay` requires the failure to reproduce. Both check
the domain and the structure of any unused suffix. The worker compares the
recorded value with the inclusive `fail_at` and `fail_through` bounds.
Raising the floor or lowering the ceiling past that value changes the
verdict to `pass`. Excluding it from the generator interval rejects the
recording.

The v1 reader accepts raw or zlib-compressed tapes and redundant sign
bytes. `WideIntegers.blob` writes only the consumed integer, in the
shortest signed little-endian representation. Replay uses the shared
64 KiB limit on the decoded tape, including ten bytes of record headers
for a single variable-width integer. The [native tests](wide_replay_tests.blood)
check both signs around 2⁴⁰⁹⁵, including a truncated record.

From `properties/`, run all ten replay variants per recorded interval.

```sh
python wide_replay.py --worker blood ../implementations/blood/worker --out /tmp/blood-wide-replay.json
```

## Generate dependent values and sequences

Use `Series.generate` to inspect all generated draws and choices. For example,
`Series { kind: .Dependent, low: -5, high: 5 }` generates two endpoints and
a third value between them. The [native tests](series_tests.blood) check that
the third choice still respects both endpoints after a previous draw is copied.

- `.Filter` retries a value divisible by `divisor` up to twice. An interrupted
  callback has no draws and retains all three choices.
- `.Flatmap` draws a nonnegative length followed by that many Boolean flags.
- `.Flags` and `.List` use `minimum` and `maximum` lengths up to 1,024.
  Variable-length traces record each continuation decision separately,
  including forced decisions. Boolean values use 0 and 1 in the native
  vector. The worker turns them into JSON Booleans. It also maps sampled
  indices to the corresponding palette entries.
- `.Permutation` and `.Subsequence` sample from `population` positions
  without replacement. For example, both copies of `"a"` survive a
  permutation of `["a", "a", "b"]`. The tape records each choice in the
  remaining pool. Native draws return original indices, sorted into input
  order for subsequences.
- `.Dict` alternates distinct key positions and Boolean values. The worker
  expects unique string keys. It stops requesting choices when the pool
  runs out, even if the generator normally adds a continuation marker.

Population sizes are limited to 1,024. For subsequences and dictionaries
set `minimum` and `maximum` within the population size.

## Replay integer lists and counted choices

Use `series_blob(event.choices)` to save a generated history entry as a
v1 choice tape. `Series.inspect_list(blob, predicate)` invokes a verdict
callback with the list elements. `Series.replay_list` returns a result
only when the failure still reproduces. Variable lists require a Boolean
at each optional continuation. Before the minimum length, a forced
continuation consumes one tape slot regardless of its type or value.
At the maximum length the list always stops, even if the tape ends just
after the last element. Replay returns the canonical markers in both
cases. A fixed length consumes exactly that many integers with no markers.
The worker uses Blood's `BigInt` for sums and thresholds so a sum can
exceed the signed 64-bit range of an individual element.

`Counted.inspect` and `Counted.replay` read a count followed by that many
integer choices. Their callback receives the count followed by the values.
With `sized: true` and a positive count, elements range from zero through
`high / count`. Both APIs validate all declared tape records and return the
consumed prefix. The count is limited to 1,024.

See the [native replay tests](list_replay_tests.blood) for generated list
round trips, repaired predicates, and rejected tapes.

## Shrink a variable-length list

`Series.check_list` accepts a predicate on the complete vector. Here a
sum of 14 needs at least three elements, because each can contribute at
most six. From the initial failure [6, 2, 6, 4], Blood removes an element
and transfers weight to the right to reach [2, 6, 6].

```blood
test "a sum larger than two elements shrinks by moving weight right" {
    let g = Series { kind: .List, high: 6, maximum: 4 }
    let result = g.check_list(Settings { seed: 0, budget: 32 }) { xs =>
        let total: i64 = 0
        for x in xs { total = total+x }
        if total >= 14 { Verdict.Fail } else { Verdict.Pass }
    }
    let .Some(r) = result else { assert false
        return }
    assert r.trace.len() == 173
    assert r.trace[172].draws == [2,6,6]
}
```

The worker also accepts an inclusive `fail_at` through `fail_through` sum
window. Shrinking supports a lower element bound of zero, an upper bound
through 2⁶¹ and variable lengths up to 1,024. The fixed-length case
supports pairs. Negative ranges, other fixed lengths and replay for
other series kinds remain open. The [native tests](list_shrink_tests.blood)
check the example above, a repaired predicate, forced minimum lengths and
a continuation that runs out of choices.

Blood 0.0.19 matched 336 histories from the V list campaign and 337 from
its earlier run, including overlapping cases. A separate comparison matched
288 fresh programs across 12 sum families with budgets from 1 to 64.
From `properties/` run the following checks against hegeltest 0.6.1 and
libhegel 0.53.8.

```bash
w=../implementations/blood/worker
python report_matrix.py reports/{v-lists,v-lists-before}.json --worker blood "$w" --out /tmp/bllists.json
sums=()
for f in sum sum-pairs sum-wide-pairs sum-byte-boundaries sum-triplets sum-span sum-required-triples sum-required-four sum-nonempty sum-min-two sum-continuation sum-window; do
  sums+=(--family "$f")
done
python differential.py "${sums[@]}" --vary-budget --seed 1452713 --cases 24 --out /tmp/blood-lists271.json --worker "$w"
```

## Shrink a fixed pair

`Series.check_pair` draws two integers from zero through a shared upper
bound of at most 2⁶¹. The callback sees the complete list. For example,
the first failing pair below is [6, 5]. Shrinking reduces it to [0, 7].

```blood
test "sum below seven" {
    let g = Series { kind: .List, high: 9, minimum: 2, maximum: 2 }
    let result = g.check_pair(Settings { seed: 8802065995614469676, budget: 3 }) { xs =>
        if xs[0]+xs[1] >= 7 { Verdict.Fail } else { Verdict.Pass }
    }
    let .Some(r) = result else { assert false
        return }
    assert r.status == .Fail
    assert r.trace[r.trace.len()-1].draws == [0,7]
}
```

The [native tests](fixed_pair_tests.blood) check the probe order from F218,
replay with a changed threshold, cached failures and the 500-improvement
limit. A deletion with one choice left records that choice and interrupts
before calling the predicate.

Blood 0.0.19 matched all 205 historical inputs and 24 fresh programs with
inclusive failure windows. From `properties/` run the following checks.

```bash
w=../implementations/blood/worker
python differential.py --family fixed-pair-window --vary-budget --cases 24 --seed 1452705 --out /tmp/blood-window270.json --worker "$w"
python report_matrix.py reports/{pair-order,pair-order-seams,pair-order-fresh,pair-cache,pair-limit}.json /tmp/blood-window270.json --worker blood "$w" --out /tmp/blood-fixed-pairs.json
```

## Generate and shrink counted sequences

`Counted.check` takes a predicate on the count. The callback trace records
that count followed by the generated elements. A sized sequence of three
elements with a maximum count of ten gives each element a range of zero
through three. Here the minimum failing count is three.

```blood
test "shrink a counted sequence to three elements" {
    let g = Counted { low: 0, high: 10, sized: true }
    let result = g.check(Settings { seed: 42, budget: 80 }) { count =>
        if count >= 3 { Verdict.Fail } else { Verdict.Pass }
    }
    let .Some(report) = result else {
        assert false
        return
    }
    assert report.status == .Fail
    assert report.trace[report.trace.len()-1].draws == [3,0,0,0]
}
```

[Native tests](counted_tests.blood) check all eleven possible minima for
this maximum with and without dependent bounds. Generation starts at
zero and supports maxima through 1,024. Shrinking a positive minimum
currently requires a maximum of ten or less. With a higher maximum the
reducer supports a failing count of zero.

The difference between generation and replay matters at seed 4, budget
11, maximum 2 and `sized: true`. Copying a 2 into the count of `[1,2]`
tightens the bound to one. Generation repairs the element and draws a
new one, yielding `[2,1,0]`. Replaying an explicit `[2,2,0]` fails
validation.

From `properties/`, regenerate the 216 fresh cases across 18 families
and compare them with the two saved V campaigns.

```bash
w=../implementations/blood/worker
families=()
for f in $(python -c 'import json; print(*(b["family"] for b in json.load(open("reports/v-counted.json"))["batches"]))'); do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --vary-budget --seed 1452661 --cases 12 --out /tmp/blood-count266.json --worker "$w"
python report_matrix.py reports/{v-counted-before,v-counted}.json --worker blood "$w" --out /tmp/blood-counted-matrix.json
python recheck.py /tmp/blood-count266.json reports/{v-counted-before,v-counted}.json --replay-only --check-fixed --exact-blob --worker "$w"
```

## Differential checks

From `properties/` with hegeltest 0.6.1 and libhegel 0.53.8, run the following Bash commands.

```bash
families=()
for k in boolean integer weighted wide dependent flatmap filter sparse exhausted discard integer-edges integer-int63 integer-landmarks integer-tails probability-edges probability-neighbors probability-mantissa probability-half dependent-edges dependent-compact filter-boundaries; do
  families+=(--family "$k")
done
python differential.py "${families[@]}" --cases 32 --seed 1452111 --vary-budget \
  --out /tmp/blood211.json --worker ../implementations/blood/worker
```

All 672 varied-budget histories matched. Earlier programs revealed missed copies of repeated choices after ten valid examples, and a rounding discrepancy in the integer distribution's tails. The worker now keeps a history of typed draw positions and performs the same range reduction as the other engines. These are finite comparisons.

The first four-family run had 25 discrepancies in 64 programs. Rechecking those inputs, four reductions and the 672 fresh programs produced zero differences. For example, the reduced dependent case uses seed `15755400384261495949`, bounds 0 through 1 and an 11-call budget. It exercises the first callback where a copied choice can affect the stream.

The following run verified 47 original failures and 47 changed predicates, with 17 nonfailures skipped.

```sh
python recheck.py reports/v-generation.json --family threshold --family even \
  --replay-only --check-fixed --worker ../implementations/blood/worker
```

The scalar campaign below matched all 672 generated histories, 498 independent replays and 498 changed predicates. A shifted window at seed `15848095250000803173` exposed a tape mismatch. For a final choice of −2⁶² the raw payload is 18 bytes. The encoder now emits the smaller 17-byte zlib payload, matching the reference.

```bash
families=()
for k in threshold even mapped mapped-even unsigned-threshold window sparse-threshold divisible divisible-window negative-window offset-threshold crossing-window shifted-window shifted-divisible mapped-window descending-map integer-byte-window integer-tag-window int32-window signed-endpoints bounded-integral; do
  families+=(--family "$k")
done
python differential.py "${families[@]}" --cases 32 --seed 1452121 --vary-budget \
  --out /tmp/blood212z.json --worker ../implementations/blood/worker
python recheck.py /tmp/blood212z.json --replay --check-fixed --worker ../implementations/blood/worker
```

The binary and Unicode campaign matched 320 generated histories and 320
independent replays. The replay check exercises raw and compressed envelopes
and rejects truncated tapes when the program requires a choice. A separate
comparison matched 1,522 historical inputs.

```bash
w=../implementations/blood/worker
python differential.py --family binary --family byte-lengths --family byte-plateau \
  --family text --family alphabet --family alphabet-order --family unicode \
  --family unicode-seams --family string-boundaries --family character-filters \
  --cases 32 --seed 1452131 --vary-budget --out /tmp/blood213.json --worker "$w"
python address_replay.py /tmp/blood213.json --out /tmp/blood213replay.json --worker blood "$w"
python report_matrix.py reports/{nim-strings,clojure-sized,rust-sized,haskell-sized-before}.json \
  --out /tmp/blood213hist.json --worker blood "$w"
```

A fresh comparison matched all 448 series histories across 14 families.

```bash
families=()
for k in dependent dependent-compact dependent-edges flatmap filter filter-boundaries discard flags list list-boundaries list-saturation list-precision palette fixed-vector-copies; do
  families+=(--family "$k")
done
python differential.py "${families[@]}" --cases 32 --seed 1452141 --vary-budget \
  --out /tmp/blood214.json --worker ../implementations/blood/worker
```

The positional generators matched 320 further varied-budget programs,
including repeated input values and dictionaries at full capacity.
Rechecking the 448 earlier series inputs also produced zero differences.

```bash
python differential.py --family permutation --family subsequence \
  --family repeated-populations --family dict --family dict-capacity \
  --cases 64 --seed 1452151 --vary-budget --out /tmp/blood215.json \
  --worker ../implementations/blood/worker
python recheck.py /tmp/blood214.json --worker ../implementations/blood/worker
```

The list replay suite passed 117 checks. Both F220 tapes reproduced the
same failing list and canonical blob. The fixed-pair suite checked
42 reproductions and 42 negative controls. Two saved counted campaigns
passed 1,799 and 975 checks. A fresh counted run passed 493 checks across
32 examples, including malformed tapes and predicates that no longer fail.
An overlapping strict recheck matched 401 failures and 401 repaired
predicates, skipping 244 programs with no failure tape.

```bash
w=../implementations/blood/worker
python list_replay.py --worker "$w" --ids blood --record /tmp/blood216list.json
python list_forced.py --worker blood "$w" --out /tmp/blood-forced.json
python pair_replay.py reports/fixed-pair-wide.json --worker "$w"
python counted_replay.py reports/counted-replay.json --worker "$w"
python counted_replay.py reports/counted-replay-shrunk.json --worker "$w"
python counted_replay.py /tmp/blood216counted.json --cases 32 --seed 1452161 --shrink --worker "$w"
python recheck.py reports/{list-multiple-high-before,list-minima-before,ruby-list-minima-before,list-minima-multiple,list-minima-extra,list-extra-boundary,list-minima-seams,fixed-pair-wide,typescript-counted}.json \
  --replay-only --check-fixed --worker "$w"
```

Two fresh campaigns matched 576 generated histories. They exercise
dependent bounds that cross the small-pool cutoff, intervals up to the
full unsigned 64-bit range and the sampler change at signed 128-bit limits.
An additional 1,522 historical inputs and six reductions also matched.

```bash
w=../implementations/blood/worker
python differential.py --family dependent-pool --family dependent-span \
  --family dependent-unsigned --family unsigned64 --cases 64 --seed 1452452 \
  --vary-budget --out /tmp/blood2452.json --worker "$w"
python differential.py --family signed-wide-tail --family integer-seam \
  --family integer-upper-seam --family integer-i128-seam --family bigint \
  --cases 64 --seed 1452462 --vary-budget --out /tmp/blood2462.json --worker "$w"
python recheck.py /tmp/blood2452.json /tmp/blood2462.json --worker "$w"
python recheck.py reports/{bigint-before,bigint,dependent-unsigned-holdout,dependent-unsigned,cpp-bigint,clever-unsigned-before,julia-dependent-unsigned-before}.json \
  --worker "$w"
```

The wide failure campaign matched 240 histories. The first encoder chose
a different valid zlib block in six of eight early `replay-block-width`
cases. Hegel reduced one to a singleton at 2²⁹⁶, seed
`1606053297879278095`, budget one. The integer takes 38 signed bytes.
Together with the ten-byte record header this reaches the 48-byte switch
to dynamic Huffman coding. The revised encoder matches both the decoded
value and the exact envelope. Combining four historical reports with the
fresh campaign matched 620 generated inputs, three reductions, 546
independent replays and 546 changed predicates.

```bash
w=../implementations/blood/worker
python differential.py --family i128-failure --family wide-residue \
  --family wide-offset-failure --family replay-block-width --family replay-block-pattern \
  --cases 48 --seed 1452502 --vary-budget --out /tmp/blood2502.json --worker "$w"
python recheck.py reports/{signed-wide,wide-offset-before,wide-residue-local,ocaml-block-before}.json \
  /tmp/blood2502.json --replay --check-fixed --exact-blob --worker "$w"
```

## Independent child streams

A fork creates a child with its own cursor. The root is stream zero. Children
are numbered in creation order. The predicate receives the draws in call
order as arbitrary-precision integers, with flags represented by zero and one.

```blood
test "an integer in a child stream" {
    let plan = BranchPlan { shrink: true, steps: [
        BranchStep { op: .Fork, source: 0 },
        BranchStep { op: .Integer, source: 1, low: whole(0), high: whole(100) },
    ] }
    let result = plan.check(Settings { seed: 42, budget: 80 }) { xs =>
        if xs[0].sub(whole(17)).is_neg() { Verdict.Pass } else { Verdict.Fail }
    }
    let .Some(report) = result else {
        assert false
        return
    }
    assert report.status == .Fail
    assert report.trace[report.trace.len()-1].draws[0] == whole(17)
}
```

The [native tests](branches_tests.blood) also replay the reduced failure
with a changed predicate. Shrinking covers a chain ending in one
integer, two integers in a shared child, and one integer in each of two
siblings. More general interleavings support generation and replay.
For two draws the maximum interval width per axis is 2⁶⁰. A shared child
requires matching bounds or two nonnegative ranges starting at zero.
The short-block encoder covers tapes through 4,096 bytes. Exact compression
outside that range is unverified.

Blood 0.0.19 matched 432 fresh programs across nine stream families.
The combined replay check reproduced 1,096 exact failures, passed 1,096
changed predicates and skipped 382 nonfailures. Run from `properties/`
after building the worker.

```bash
w=../implementations/blood/worker
families=()
for f in clone-{streams,failures,cancellation,interleaved,idle-chain,shrink,window,offset-window,unsigned-seam}; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --vary-budget --seed 1452591 --cases 48 --out /tmp/blood-streams259.json --worker "$w"
python recheck.py /tmp/blood-streams259.json reports/{v-streams,java-streams,java-streams-before,branch-blocks-before,branch-blocks,branch-probe}.json --replay-only --check-fixed --exact-blob --worker "$w"
python clone_prefix.py --worker blood "$w" --out /tmp/blood-prefix.json
```

### Shrinking pairs

Two draws with the same failure predicate can reduce to different answers
depending on the stream structure. At seed 42 with a budget of 32, fail
when the sum of two integers from 0 through 100 reaches 17. In one child
the final draws are `[0,17]`. With two siblings drawn in reverse creation
order the final draws are `[17,0]`. In the [native test](branches_tests.blood)
the traces include 46 and 82 interrupted attempts respectively. Each
replay passes after raising the threshold by one.

All 204 fresh programs across 17 paired and sibling families matched the
pinned oracle. Adding 96 wide reduction cases to the replay check yielded
237 byte-exact failures, 237 successful predicate changes and 63 skipped
nonfailures. To regenerate the sample from `properties/`, use the same
worker as above.

```bash
pairs=()
for f in $(python -c 'import json; print(*(b["family"] for b in json.load(open("reports/erlang-pairs.json"))["batches"]))'); do
  pairs+=(--family "$f")
done
python differential.py "${pairs[@]}" --vary-budget --seed 1452611 --cases 12 --out /tmp/blood-pairs261.json --worker "$w"
python recheck.py /tmp/blood-pairs261.json reports/branch-blocks-shrink.json --replay-only --check-fixed --exact-blob --worker "$w"
```

## Generate and replay binary trees

`Trees.check` draws a signed integer leaf or two child trees. A completed
tree stores nodes in postorder, so each child index precedes its parent
and the root comes last. The example below fails for the first pair,
replays its original tape, and checks a changed predicate against it.

```blood
fn more_than_one_leaf(tree: BinaryTree) -> Verdict {
    if tree.nodes.len() > 1 { return .Fail }
    .Pass
}

test "save and replay an unshrunk binary tree" {
    let trees = Trees { depth: 4, leaves: 7, low: -3, high: 4 }
    let .Some(report) = trees.check(Settings { seed: 42, budget: 16 },more_than_one_leaf) else {
        assert false
        return
    }
    assert report.status == .Fail && report.trace.len() == 2
    let .Some(event) = trees.replay(report.blob,more_than_one_leaf) else {
        assert false
        return
    }
    assert event.tree.nodes == report.trace[1].tree.nodes
    assert event.tree.nodes[0].value == -2 && event.tree.nodes[1].value == 3
    let repaired = trees.replay(report.blob) { tree =>
        if tree.nodes.len() > 3 { Verdict.Fail } else { Verdict.Pass }
    }
    assert repaired.is_none()
}
```

The [native tests](tree_tests.blood) also check copied subtree spans after
retries. Blood accepts depths 0 through 64 and leaf budgets 1 through
1,024. Tree failures preserve the first failing draw. Tree shrinking
remains open.

The four varied-budget families matched 128 fresh programs. A second run
matched 96 trees near signed integer boundaries. The two fresh campaigns
and 65 historical integer cases passed independent replay in compressed
and uncompressed envelopes. All eleven marker probes passed. A forced
third stop can be reconstructed if absent. An ordinary stop is required.
These replay checks compare decoded choices. Exact compressed bytes remain unverified.

Run from `properties/` with the built worker.

```bash
w=../implementations/blood/worker
python differential.py --family tree --family tree-budgets --family tree-capacity --family tree-limits \
  --vary-budget --cases 32 --seed 1452671 --out /tmp/blood-trees267.json --worker "$w"
python tree_integers.py --seed 14526711 --cases 96 --out /tmp/blood-tree-signed267.json --worker "$w"
for input in /tmp/blood-trees267.json /tmp/blood-tree-signed267.json reports/cpp-tree-integers-before.json; do
  python tree_replay.py "$input" --worker "$w"
done
python tree_markers.py --worker blood "$w" --out /tmp/blood-tree-markers.json
```

## Structured draws

`Shape.generate` combines tuples, branches, sequences and binary trees.
Primitive fields can draw integers, booleans, constants, samples or affine
maps. A repeated integer choice can move between fields even when the
fields apply different transformations. This example checks the result of
each map against its own raw choice.

```blood
test "each affinefield maps its own copied raw integer" {
    let record = Shape { kind: .Tuple, parts: [
        Shape { kind: .Affine, low: 0, high: 100, scale: 3 },
        Shape { kind: .Affine, low: 0, high: 100, scale: -2, offset: 1 },
    ] }
    let .Some(r) = record.generate(Settings { seed: 1, budget: 48 }) else {
        assert false
        return
    }
    for event in r.trace {
        let .Number(x) = event.draw.items[0].atom else { assert false
            return }
        let .Number(y) = event.draw.items[1].atom else { assert false
            return }
        assert x == 3*event.choices[0].value
        assert y == 1-2*event.choices[1].value
    }
}
```

Use `.Unique` for distinct integers in draw order or `.Set` for the same
generation rules with sorted wire output. Duplicate attempts still appear
in the choices. The [native tests](composition_tests.blood) check adjacent
integers near 2⁶⁰ and trace three paths to the same value.

Shapes support generation through 100 nested levels with up to 1,024
elements per sequence. General shrinking and replay of composed records
remain open. The 14-family campaign matched 336 fresh programs. Extending
the budget to 48 and adding flag and palette sequences matched 384 more.
From `properties/` run the following checks.

```bash
w=../implementations/blood/worker
shapes=()
for f in product branch records mixed-records nested nested-limits tuple-copies affine-copies nested-alias-paths alias-branches unique set unique-precision unique-pressure; do
  shapes+=(--family "$f")
done
python differential.py "${shapes[@]}" --vary-budget --cases 24 --seed 1452681 --out /tmp/blood-shapes268.json --worker "$w"
python differential.py "${shapes[@]}" --family palette --family flags --budget 48 --cases 24 --seed 14526811 --out /tmp/blood-shapes-long268.json --worker "$w"
python report_matrix.py reports/{v-shapes,v-shapes-long,blood-trees}.json --worker blood "$w" --out /tmp/blood-shapes-matrix.json
```

## Generate and replay addresses and UUIDs

`Addresses.generate` returns one `AddressEvent` per callback. Each event
exposes the projected string in `draw` and the original constrained choices
in `fields`. Use `blob()` to save these choices and `replay` to apply the
same generator to them.

```blood
let net = Addresses { kind: .IPv4, base: .Some(0xc0000200), prefix: 24 }
let .Some(events) = net.generate(Settings { seed: 42, budget: 16 }) else {
    assert false
    return
}
assert events[0].draw == "192.0.2.0"
let .Some(saved) = net.replay(events[1].blob()) else {
    assert false
    return
}
assert saved.draw == events[1].draw
```

Supply an aligned network base and prefix from 0 through 32 for a single
bounded IPv4 draw. Omit both for general IPv4 addresses. With `kind: .IPv6`,
set `mixed: true` to select IPv4 or IPv6 before drawing an address. IPv4
uses dotted decimal. IPv6 and UUIDs use 32 lowercase hex digits.

For `kind: .UUID`, a version from 1 through 5 sets version and variant bits
after sampling. The default version 0 maps the all-zero word pair to one.
With version 0 and `allow_nil: true`, a separate Boolean can produce the nil
UUID without consuming either word. The tape preserves the original choices.

`WideIntegers.tuples(settings,2)` draws a pair with identical integer bounds.
Each position gets its own span, so Hegel can copy between them after the
first ten callbacks. Both UUID words belong to one generator and remain
independent of this copy step. The worker supports homogeneous wide tuple
generation. Address and UUID failure tapes support replay. Shrinking these
generators remains open.

From `properties/`, compare fresh traces, both replay envelopes and missing
final choices.

```sh
w=../implementations/blood/worker
python differential.py --family ipv4 --family ipv4-boundaries --family ipv6 --family uuid \
  --vary-budget --cases 48 --seed 1452702 --out /tmp/blood-addresses.json --worker "$w"
python address_replay.py /tmp/blood-addresses.json --worker blood "$w" --out /tmp/blood-address-replay.json
python report_matrix.py reports/address-law-*.json --worker blood "$w" --out /tmp/blood-address-laws.json
```

## Generate and replay floating-point values

`Floats.domain()` turns optional endpoints into an inclusive interval. Set
`low_open` or `high_open` to step inward by one representable value at the
selected width. Both endpoints must be exactly representable at that width.
An invalid or empty interval returns `.None`.

```blood
let spec = Floats { width: 32, low: .Some(0.0), high: .Some(1.0), low_open: true }
let .Some(domain) = spec.domain() else {
    assert false
    return
}
let .Some(trials) = domain.generate(Settings { seed: 42, budget: 16 }) else {
    assert false
    return
}
let .Some(saved) = domain.replay(trials[1].blob()) else {
    assert false
    return
}
assert saved.raw.to_bits() == trials[1].raw.to_bits()
assert saved.value > 0.0 && saved.value <= 1.0
```

The tape stores `raw`, the complete binary64 choice. `value` is the
public draw, including any binary32 rounding or overflow projection.
The default width is 64. Without bounds the generator also samples
infinities and NaNs. Compare bit patterns to distinguish the two zeros
and preserve NaN payloads. The worker renders each draw as 16 hex digits.

Run the following checks from `properties/` to exercise endpoint parsing,
open bounds, replay with changed bounds and binary32 rounding ties.

```sh
w=../implementations/blood/worker
python report_matrix.py reports/float-open-{closed,lower,upper,both}.json reports/float-endpoints.json \
  --out /tmp/blood-float-endpoints.json --worker blood "$w"
python float_bounds.py --worker blood "$w" --out /tmp/blood-float-bounds.json
python float_rounding.py --worker blood "$w" --out /tmp/blood-float-rounding.json
```

## Frozen corpus

From this directory run `./worker --verify`. The native verifier compares complete events and results for supported programs. It matched all 739 histories, comprising 25,261 callbacks, and independently verified 198 failure tapes and final events. All 64 previously replay-only list histories matched through generation and shrinking. No histories were skipped.


## Why can a shorter list be harder to save?

A recorder saves 93 signed readings. A second property reads just the first
50, so its recording needs a new compression table. One header code would
take eight bits. DEFLATE allows seven here. Blood splits a shorter code and
redistributes the lengths to keep the header valid.

The regression keeps 36 of those 50 readings. Run it from this directory.

```sh
blood test -k 'limited header'
```

The test checks every byte, including the header. A successful round trip
alone could miss two encoders choosing different representations.

## How far back can a recording copy?

Imagine writing the eleven letters `ABCDEFGHIJK` twice, with the second
copy starting 4,050 bytes after the first. The entire recording, including
the integer header, takes 4,096 bytes before compression. The writer can
replace the second occurrence with a pointer back to the first.

Run this check from the package directory.

```sh
blood test -k distant
```

The [test](branches_tests.blood) opens a recording saved by the pinned
Rust writer. It checks both the decoded length and the exact saved string.
Try replacing the last assertion with `assert payload(scalar_envelope(raw)) == Option.Some(raw)`.
That weaker test also passes when the writer chooses different bytes.

## Which prices belong to the receipt?

A scanner records `[2, 3, 4, 8]`. The first number says to read two
prices. The final 8 is a leftover. Does the bill reach seven?
Run this from the package directory after building the worker.

```sh
./worker <<'EOF'
{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":8,"sized":true,"fail_at":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
EOF
```

Look for `"draws":[2,3,4]`. The worker uses `Counted.inspect` to
read the packet. Adding 3 and 4 reaches the threshold, so the verdict
is `fail`. Raise `fail_at` to 8 to get a pass with the same saved bytes.

## Can a shared limit silence the alarm?

A meter sends up to ten readings and raises an alarm if they add up
to 13 or more. Run the same seed twice after building the worker.

```sh
./worker <<'END'
{"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":false,"fail_at":13,"shrink":false},"seed":275,"budget":1}
{"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":true,"fail_at":13,"shrink":false},"seed":275,"budget":1}
END
```

The first number in each tape tells you how many readings to expect.

| Limit | First tape | Total | Result |
| --- | --- | ---: | --- |
| Ten per reading | `[3, 7, 3, 3]` | 13 | Fail |
| Ten shared | `[3, 2, 1, 1]` | 4 | Pass |

Sharing gives each reading at most three units. Lower `fail_at` to
four to see both packets trigger the alarm. With shrinking off, the
runner keeps the packet that first triggered it.

## Why try a larger packet after reaching zero?

Suppose a meter must report a positive total. An empty packet already
breaks that rule. The shrinker still checks nearby counts. Watch the
first three probes by sending this line to the worker.

```json
{"seed":0,"budget":2,"program":{"kind":"counted-sum","lo":0,"hi":5,"sized":false,"fail_at":0,"fail_through":0,"shrink":true}}
```

| Draws | What the meter received | Verdict |
| --- | --- | --- |
| `[1, 4]` | One reading of four | Pass |
| `[5, 2, 3, 0, 4, 5]` | Five readings totaling fourteen | Pass |
| `[2]` | A count of two with no readings available | Interrupted |

Add `"multiple_of": 3` inside `program`. The first two totals now
get rejected. The third probe still runs out of readings. The final
tape stays `[0]`, the count followed by no readings.

## Which reading broke the silence?

A disconnected meter should report only zeros. The first packet to
break that rule contains a one and a zero. Can we drop either reading?

Send this request to the worker.

```json
{"seed":42,"budget":16,"program":{"kind":"counted-sum","lo":0,"hi":2,"sized":false,"fail_at":1,"shrink":true}}
```

The runner tries an empty packet. It passes. Keeping just the first
reading still exposes the signal, so the runner accepts `[1, 1]`.
The first one is the count. Replacing the remaining reading with
zero makes the test pass again.

Add `"fail_through": 1` inside `program`. The last probe, `[1, 2]`,
now passes. The smallest failure stays the same under both rules.

## Can seven shrink to one?

Send the request below to the worker. Look for the first failure
and the two attempts marked `"accepted": true`.

```json
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":false,"fail_at":1,"shrink":true}}
```

| Readings | Tape | What changed |
| --- | --- | --- |
| 7, 3, 3 | `[3, 7, 3, 3]` | First signal |
| 7 | `[1, 7]` | Dropped the last two readings |
| 1 | `[1, 1]` | Lowered the remaining reading |

Why does `[7]` appear twice in the trace? Removing the count leaves
seven in the count position. Each attempt now asks for seven readings
and has none left. Both are interrupted. A single reading of seven
needs **two** choices, `[1, 7]`.
