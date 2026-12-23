# Hegel in Clever

## Let the first draw constrain the second

Clever generates the seed for each trial. The first integer becomes the lower
bound for the next one.

[Running the law](#running-the-law)

```clever
fun bounded(seed: U64): Bool {
    var root = stream(seed)
    var s = root.child(false)
    val x = s.integer(-32,32)
    val y = s.integer(x,32)
    x >= -32 && x <= y && y <= 32
}
law orderedDraws(seed: U64): bounded(seed)
```

### What to expect

Equal draws are legal. Tighten `x <= y` to `x < y` and a pair of equal values
becomes a counterexample.

---

## Running the law

This example is part of [worker.clvr](worker.clvr). In
`implementations/clever`, run the following commands with
[Clever 0.4.0](https://github.com/cleverlang/cleverlang/releases/tag/v0.4.0).

```sh
clever check worker.clvr
clever test worker.clvr --law orderedDraws --n 12 --seed 42
```

The law runner exercised 248 inputs including its own boundary cases.
This is a randomized test. It does not establish a formal proof.

## Find and shrink a failure

Use `Integers(lo,hi,scale,offset)` to draw an integer and test
`scale*x + offset`. The callback returns `true` for a failure, `false` for
a pass or `null` to reject a draw. Here the predicate fails at 17.
The smallest failing raw choice is 8. Raising the threshold to 18
repairs the counterexample.

```clever
fun shrinkExample(): Bool {
    val g = Integers(0,20,2,1)
    val r = g.check(42,128,false) { y -> y >= 17 } ?: return false
    val x = r.failure ?: return false
    x == 8 && g.replay(rawBlob(x)) { y -> y >= 17 } && !g.replay(rawBlob(x)) { y -> y >= 18 }
}
law affineShrink(): shrinkExample()
```

The arguments to `check` are the seed, valid-case budget and whether to
suppress the filter health check. An unsupported configuration or a
non-reproducible failure returns `null`. A report retains all callbacks
in `trace`. Its optional `failure` is the minimized raw choice. Use
`canonicalBlob` to serialize the choice for another run.

```sh
clever test worker.clvr --law affineShrink --n 12 --seed 42
clever test worker.clvr --law shortCompression --n 12 --seed 42
```

## Replay an affine failure

The tape records the choice 8. The map `2*x + 1` turns that into
17 for the callback. Raising the threshold to 18 makes the old
counterexample pass.

```clever
fun repaired(): Bool {
    val g = Integers(0,20,2,1)
    val blob = rawBlob(8)
    g.replay(blob) { y -> y >= 17 } && !g.replay(blob) { y -> y >= 18 }
}
law affineReplay(): repaired()
```

Run both replay laws from the package directory.

```sh
clever test worker.clvr --law affineReplay --n 12 --seed 42
clever test worker.clvr --law signedTape --n 12 --seed 42
```

The affine example passed. The signed tape law checked 248 inputs.
`Integers.replay` returns true only if the recorded choice is valid
and still fails. Use `Integers.inspect` to get the choice and the
mapped value independently of the predicate.

## Check dependent bounds

The first two choices are independent integers in the original domain.
The third must stay between them, even if the runner copies a previous
choice and the interval collapses. The small domain and 24 callbacks
exercise the copy attempts that start after ten valid cases.

```clever
fun betweenParents(seed: U64): Bool {
    val g = Series(Shape.Dependent,-3,3,0,0,1)
    val run = g.generate(seed,24,false) ?: return false
    for (i in 0u64 until run.rows.len) {
        val xs = run.rows[i].words.share()
        if (xs.len != 3) { return false }
        if (xs[2] < xs[0] && xs[2] < xs[1]) { return false }
        if (xs[2] > xs[0] && xs[2] > xs[1]) { return false }
    }
    run.rows.len == 24
}
law dependentBounds(seed: U64): betweenParents(seed)
```

Run `./worker --self-test` after building. It checks this property,
subsequence positions and filter exhaustion over 64 seeds. The
filter control rejects all three attempts in a callback. It expects
the health check at 50 interrupted callbacks or exhaustion after 459
if the check is suppressed.

For unsigned bounds use `unsignedSeries(lo, hi, true)` with two `U64`
endpoints. Calling `natural(row.words[2])` returns the third value as a
`U64`. Passing `false` to the constructor requests a single integer per
callback. For a direct draw from a `Case`, use `s.unsignedInteger(lo,hi)`.
The native self-test checks both sides of 2⁶³, a 255-wide interval at
the top of the unsigned range, a constant and the full unsigned range
over 64 seeds with 24 callbacks per interval. The independent
`unsignedOrder` law checks that the internal word representation
preserves order and round trips exactly.

Use `Shape.Numbers` or `Shape.Flags` for lists, `Shape.FlatMap` for an
integer followed by that many Booleans, and `Shape.Filter` for a
bounded integer excluding multiples of the divisor. The raw choices
remain in `Row.words` even when a filter only returns its last draw.
For permutations, subsequences and dictionaries, `Series.positions`
converts each choice among the remaining positions into an index in
the original population. Equal values can occupy different positions.

## Build and run

The tested Linux x86-64 distribution was
`clever-0.4.0-linux-x86_64.tar.gz`, SHA-256
`3ebc234161a11873835ed7b9d195b41e2bb0abd4b8aeeb9ca5459b75be1a6bcb`.

```sh
clever c worker.clvr --exe --link -lm -o worker
./worker --self-test
printf '%s\n' '{"program":{"kind":"integer","lo":-5,"hi":6},"budget":3,"seed":1}' | ./worker
cd ../..
implementations/clever/worker fixtures/*.json fixtures/oracle/*.json
```

The sample returns the three draws 0, 1 and 4. The worker takes one
JSON request per line. File arguments instead select the standalone
verifier, which compares supported histories to the frozen corpus.

Run the verifier from the repository root. Clever confines file reads
to the current directory tree. The worker requests a 256 MiB heap
limit for the largest frozen input. It matched 739 histories and 25,261
callbacks without skipping any histories. It also independently
replayed 198 saved failures, comparing the last event and consumed
choices. These include 64 list failures. The native self-test checks ordering, signed tape round trips
and the minimum failing threshold over 4,096 seeds. It needs no fixtures.

## Does a minus sign cost a byte?

Compare 10¹⁰²³ with −10¹⁰²³. On the wire the positive number takes 1,024
decimal characters. The minus sign adds one character. In a saved test
both numbers fit in 425 signed bytes. Add the ten bytes that describe the
choice and each recording has a 435-byte body before compression.

After building the worker, run this from `properties` in the oracle environment.

```sh
python recording_widths.py --decimal --worker clever ../implementations/clever/worker --out /tmp/decimal.json
```

Look for `clever 16`. Each case must replay twice, once from raw bytes
and once from compressed bytes. An error means the worker rejected a
request. An envelope difference means both forms produced the right
choices but saving them again changed the recording.

## Limits

The worker generates Booleans, weighted Booleans, bounded integers
and affine maps with signed 64-bit outputs. Plain integer generation
accepts decimal bounds up to 2,443 characters each, including the
minus sign. A residual offset that fails 1,024 consecutive rejection
attempts returns an error. Dependent triples require both bounds to
fit either a signed or an unsigned 64-bit domain. Outside signed 64-bit
bounds, filtering requires a failure threshold. The divisor must fit
an unsigned 64-bit integer.
The worker supports parity and divisibility rejection and the
corresponding filter health check. It accepts unsigned 64-bit seeds
and test budgets from 1 through 10,000.
Replay accepts raw and zlib envelopes for integers, affine draws,
integer lists, counted sequences, child streams, binary trees, bytes and Unicode strings.
The scalar, list, counted, tree and child writers try zlib for payloads of 9–8,192 bytes and keep the shorter representation. Failure shrinking currently requires a domain
width of at most 2⁶³ − 6, leaving room for neighbor probes.
List generation supports up to 1,024 elements and signed 64-bit
integer bounds. The worker accepts string populations. Work on structured
shrinking, text and bytes shrinking and state machines remains open.

Gamma sampling
bounds the rejection loop at 1,024 attempts and returns zero if all
attempts fail. This limit was never observed in the sampled campaigns.

## Differential checks

From `properties/` with hegeltest 0.6.1 and libhegel 0.53.8, run
these Bash commands. The [fresh report](../../properties/reports/clever-generation.json)
covers 672 programs across 14 families.

```bash
families=()
for f in boolean integer wide sparse exhausted integer-{edges,int63,landmarks,tails} \
         weighted probability-{edges,neighbors,mantissa,half}; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --seed 1452213 --cases 48 --vary-budget \
  --out /tmp/clever-generation.json --worker ../implementations/clever/worker
```

The first run serialized probabilities zero and one as integer
tokens. They now use `0.0` and `1.0`. Another discrepancy involved
large integer draws. With seed `13156751560551314559`, budget 1 and
bounds −4611686018428828416 through −4035225266125404928, the first draw
was −4476545115284343808. The reference returned −4476545115284280320.
Extracting the integral exponent before calling `log2` on the normalized
fraction fixed the rounding of both endpoints.

### Unsigned bounds and dependent triples

The first campaign below matched 448 varied-budget programs. A fresh
seed then matched another 1,024 programs over the four unsigned and
large-span families. The 268 native `unsignedOrder` checks use
`clever test worker.clvr --law unsignedOrder --n 12 --seed 42` in
the implementation directory. To reproduce the differential checks,
run from `properties/`.

```bash
w=../implementations/clever/worker
wide=(--family unsigned64 --family dependent-pool --family dependent-span --family dependent-unsigned)
python differential.py "${wide[@]}" --family dependent-edges --family dependent-compact \
  --family dependent --cases 64 --seed 1452457 --vary-budget \
  --out /tmp/clever-wide.json --worker "$w"
python differential.py "${wide[@]}" --cases 256 --seed 1452461 --vary-budget \
  --out /tmp/clever-wide-holdout.json --worker "$w"
python report_matrix.py reports/{cpp-dependent,dependent-compact-before,dependent-edges,dependent-unsigned-holdout,dependent-unsigned,go-dependent-unsigned-before,java-dependent,julia-dependent-unsigned-before,nim-dependent-unsigned-before,unsigned64}.json \
  --worker clever "$w" --out /tmp/clever-dependent-history.json
```

The last comparison matched 1,702 saved programs and reductions.
In a former counterexample, both endpoints were exactly 2⁶³. The
worker rejected the request at seed `13306735003900153069`. With
budget one it now draws that exact value and uses the decimal
integer tag in the callback, choice and both bounds.

### Wide integer generation

`Case.machineInteger` accepts signed 128-bit endpoints. For larger
values, `parseWhole` reads decimal bytes, `wide(lo,hi)` prepares a
domain, and `Case.whole` draws from it. The self-test checks a
double-width product, decimal round trips, addition and subtraction
across powers of two, and bounds on generated values over 64 seeds.

For dependent triples, call `wide(lo,hi).triples(seed,budget)`. Each row
holds three exact `Whole` values. The first two, `a` and `b`, bound the
third, `x`. The `translatedTriples` law compares offsets when moving the
same interval from 2¹²⁹ to 2¹¹⁵³ over 24 callbacks, including the span
copy phase. These triples support generation only.

From `properties/`, compare scalar and dependent draws on both sides
of zero, including the raw bounds of every choice.

```bash
python report_matrix.py reports/translate-{integer,dependent}-{near,far}.json \
  --worker clever ../implementations/clever/worker --out /tmp/clever-translation.json
```

Before this change, bounds below −2⁶³ and above 2⁶⁴ − 1 were
unsupported. At seed 1452470, the worker rejected 23 of 24 signed tail programs,
11 of 24 intervals crossing the signed 64-bit boundary, and all 72
programs in the three families exercising wider integers. It matched
all 24 intervals crossing the positive boundary. All 144 inputs now
match. A fresh campaign matched another 576 varied-budget programs
across the same six families. The historical comparison matched
2,724 inputs and reduced witnesses.

```bash
w=../implementations/clever/worker
families=(--family bigint --family integer-i128-seam --family signed-cardinality
          --family signed-wide-tail --family integer-seam --family integer-upper-seam)
python differential.py "${families[@]}" --cases 96 --seed 1452473 --vary-budget \
  --out /tmp/clever-bigint.json --worker "$w"
python report_matrix.py reports/{bigint-before,bigint,cpp-bigint,go-bigint,java-bigint,julia-bigint,lean-seam,nim-bigint,signed-cardinality-before,signed-cardinality-extra,upper-seam}.json \
  --worker clever "$w" --out /tmp/clever-bigint-history.json
```

### Shrink and replay a wide integer

`Wide.check(seed,budget,suppress,predicate)` shrinks a failure in a
strictly positive or strictly negative interval. To recover the final
integer, add `origin` to the signed offset in `report.failure`. Use
`Whole.blob()` to save it, `Wide.inspect(blob)` to decode and validate
it, and `Wide.replay(blob,predicate)` to check the failure again.
The native `wideFailureReplay` law shrinks to 2²⁹⁶ + 7, checks the
negative counterpart and changes the predicate to exclude the minimum.

The five families below matched 320 fresh programs at varied budgets.
All 383 historical inputs matched generation. Of those, 323 had a
failure tape. Replay matched the final event and exact envelope on
all 323, and all 323 changed predicates stopped failing. The remaining
60 had no tape. These checks use hegeltest 0.6.1 with libhegel 0.53.8.

```bash
w=../implementations/clever/worker
python differential.py --family i128-failure --family wide-residue \
  --family wide-offset-failure --family replay-block-width \
  --family replay-block-pattern --seed 1452503 --cases 64 --vary-budget \
  --out /tmp/clever-failures.json --worker "$w"
history=(reports/{signed-wide,wide-offset-before,wide-residue-local,ocaml-block-before}.json)
python report_matrix.py "${history[@]}" --worker clever "$w" --out /tmp/clever-wide-history.json
python recheck.py "${history[@]}" --replay-only --check-fixed --exact-blob --worker "$w"
```

## Shrink a fixed pair

Use `Series(Shape.Numbers,0,hi,2,2,1).checkPair(seed,budget,pred)`.
The predicate receives two `Whole` values and returns true on failure.
The worker tests the sum against `fail_at` and an optional inclusive
`fail_through`. This path accepts nonnegative integer pairs with a
common upper bound through 2⁶² − 1. Filtering is unsupported.

The `fixedPairOrder` law runs in `./worker --self-test`. With seed
8802065995614469676, three callbacks and bounds 0 through 9, the first
sum at least seven is 6 + 5. Sorting gives [5, 6]. The accepted paths
then reach [1, 6] and [0, 7]. The law checks the probe at trace index
33, replays the minimized tape, and raises the threshold to eight to
check that the same choices now pass. An upper bound of ten excludes
the initial sum of eleven. A separate seed checks that an inspected
failure can become the minimum without an accepted callback.

From `properties/`, the following comparison matched all 205 histories,
including nine checks around the 500-improvement cap. A fresh campaign
also matched 24 programs with two inclusive thresholds. Together these
runs produced 136 failures. Every replay matched the exact blob and
every changed predicate matched the oracle. The remaining 93 programs
produced no failure to replay.

```bash
worker=../implementations/clever/worker
cases=(reports/{pair-order,pair-order-seams,pair-order-fresh,pair-cache,pair-limit}.json)
python report_matrix.py "${cases[@]}" --worker clever "$worker" --out /tmp/clever-fixed-pairs.json
python differential.py --family fixed-pair-window --vary-budget --cases 24 \
  --seed 1452706 --out /tmp/clever-window270.json --worker "$worker"
python recheck.py "${cases[@]}" /tmp/clever-window270.json --replay-only --check-fixed \
  --exact-blob --worker "$worker" --record /tmp/clever-fixed-strict.json --ids clever
```

## Shrink a variable-length list

Use `Series(Shape.Numbers,0,hi,minimum,maximum,1).checkListSum(seed,budget,low,high)`.
A callback fails when its sum lies in the inclusive interval. For a
one-sided threshold, set the upper endpoint to the largest possible
sum. The worker uses 128-bit sums, accepts lengths through 1,024 and
requires `minimum < maximum` and `0 ≤ hi ≤ 2⁶² − 1`. The shrinker
handles unfiltered sum predicates. The worker heap also limits trace size.

The `variableListShrink` law in `./worker --self-test` uses bounds
0 through 5, lengths 2 through 6, seed 42 and a failure threshold of
12. No two elements can reach the threshold. The smallest three-element
failure is [2, 5, 5]. Clever checks the 132 callbacks, including 59
interrupted attempts, then replays the saved choices against a threshold
of 13. A second example narrows the failing sums to 5 through 7 and
reaches the one-element failure [5].

From `properties/`, compare both list campaigns including the minimized
regression with the following commands. All 673 histories matched.

```bash
worker=../implementations/clever/worker
cases=(reports/{v-lists,v-lists-before}.json)
python report_matrix.py "${cases[@]}" --worker clever "$worker" --out /tmp/clever-lists.json
```

## Replay an integer list

The saved choices encode a variable list containing 1 and 3. Its sum
fails a threshold of four. Changing the threshold to five makes
the original example pass.

```clever
fun listPredicates(): Bool {
    val g = Series(Shape.Numbers,0,9,1,3,1)
    val blob = "AAUAAAABAQAKAQAAAAEBAQAKAQAAAAMBAA=="
    val row = g.inspectList(blob) ?: return false
    if ((decodeTape(g.listBlob(row)) ?: return false) != (decodeTape(blob) ?: return false)) { return false }
    val fails = g.replayList(blob) { xs -> xs.len == 2 && xs[0]+xs[1] >= 4 }
    fails && !g.replayList(blob) { xs -> xs.len == 2 && xs[0]+xs[1] >= 5 }
}
law listReplay(): listPredicates()
```

The `forcedListMarkers` law checks replay at both length bounds
(F220). Before the minimum, the list must continue. At the maximum it
must stop even when the tape ends immediately after the last element.
A supplied forced slot consumes one record, including a nested stream,
and the output contains the canonical Boolean. Between those bounds a
missing or non-Boolean marker invalidates the tape.

From `properties/`, the two forced-marker variants returned identical
events and blobs. The replay suite passed seven focused checks and
55 saved failures with both the original and raised thresholds, for
117 checks in total.

```bash
worker=../implementations/clever/worker
python list_forced.py --worker clever "$worker" --out /tmp/clever-forced.json
python list_replay.py --worker "$worker" --ids clever --record /tmp/clever-tapes.json
```

For a counted sequence, the first draw is the count. It selects the
number of elements that follow. Here a count of two gives each
element an upper bound of 8 / 2. Lowering the original bound to
seven makes the first element, four, invalid.

```clever
fun countedBounds(): Bool {
    val blob = "AAMAAAAACgEAAAACAAoBAAAABAAKAQAAAAE="
    val g = Series(Shape.SizedCounted,0,8,0,0,1)
    val narrowed = g.copy(hi = 7)
    val fails = g.replayList(blob) { xs -> xs.len == 3 && xs[0] == 2 && xs[1] == 4 }
    fails && narrowed.inspectList(blob) == null
}
law countedReplay(): countedBounds()
```

Both kinds accept at most 1,024 elements. Use `inspectList` to read a
compatible tape and `replayList` to require a failing predicate.
The worker returns the final event and a tape containing only the
consumed choices. The counted writer compares compressed and raw
envelopes and keeps the shorter one.

### Generate and shrink a count

A sized sequence with maximum 10 and count three has three elements
between zero and three. The first entry in the failure is the count.
The remaining entries are the elements. This callback fails at length
three or greater. Return `null` to reject a count.

```clever
fun atLeastThree(): Bool {
    val g = Series(Shape.SizedCounted,0,10,0,0,1)
    val r = g.checkCount(42,80,false) { n -> n >= 3 } ?: return false
    r.failure == countZeros(3) && r.trace.len == 204
}
law minimumThree(): atLeastThree()
```

The minimum is `[3,0,0,0]`. Of the 204 callbacks, 168 were interrupted
when a longer count needed more choices than the shrink attempt allowed.
Run `./worker --self-test` to check minima from zero through ten in both
sized and unsized sequences, invalid replay, copied bounds and filtering.
Count generation requires a zero lower bound. Shrinking to a positive
length currently requires a maximum of ten or less.

From `properties/`, this sample matched 216 of 216 histories.

```bash
counts=()
for f in counted-{draws,filter,filter-window,zero,one,two,three,three-wide,four,five,six,seven,eight,nine,ten,exact-length,continuation} sized-draws; do
  counts+=(--family "$f")
done
python differential.py "${counts[@]}" --vary-budget --seed 1452662 --cases 12 \
  --out /tmp/clever-count.json --worker ../implementations/clever/worker
python recheck.py /tmp/clever-count.json --replay-only --check-fixed --exact-blob \
  --worker ../implementations/clever/worker
```

## Replay controls

Run from `properties/` after building the worker.

```sh
worker=../implementations/clever/worker
python scalar_replay.py --seed 1452225 --cases 16 --worker "$worker"
python recheck.py reports/blood-scalar.json --replay-only --check-fixed --worker "$worker"
```

The first command checked 812 envelope variants including legacy
widths, extra choices, truncated inputs and clone nesting through the
100-level limit. The second independently replayed 498 failure tapes
and checked each one again with a changed predicate. The other 174
programs supplied no failure tape. Both runs had zero differences.


## Unicode and binary data

The alphabet below has two distinct scalar values. The emoji takes four
UTF-8 bytes but counts as one element. Each of the five generated strings
must survive replay with the original sequence of scalar values.

```clever
fun unicodeRoundTrip(seed: U64): Bool {
    val g = sized(false,1,6,1,0,1114111,"🙂é🙂","") ?: return false
    val rows = g.generate(seed,5)
    for (i in 0u64 until rows.len) {
        val xs = rows[i].share()
        val blob = g.blob(xs) ?: return false
        val back = g.inspect(blob) ?: return false
        if (xs != back || back.len < 1 || back.len > 6) { return false }
        for (j in 0u64 until back.len) {
            if (back[j] != 233 && back[j] != 128578) { return false }
        }
    }
    true
}
law unicodeChoices(seed: U64): unicodeRoundTrip(seed)
```

```sh
clever test worker.clvr --law unicodeChoices --n 12 --seed 42
clever test worker.clvr --law sizedControls --n 12 --seed 42
```

For binary values use `sized(true,1,8,0,0,0,"","")` to draw one through
eight octets. For unrestricted text use `sized(false,1,8,0,1114111,1114111,"","")`.
The arguments after the sizes specify the inclusive range, codec ceiling,
additional characters and exclusions. A reversed range uses only the
explicit inclusions. The sampler supports up to 1,024 elements and 2,048
combined inclusion and exclusion entries. Replay requires exactly one
choice except for an empty text alphabet, which consumes no choices.

## Clone a test case

`Plan.sample` creates independent child streams. A child keeps its own
position when a parent or sibling draws a value. `Plan.check` accepts a
Boolean failure predicate on the ordered choices. Boolean choices enter
the predicate as zero or one. The native law in [worker.clvr](worker.clvr)
checks tape round trips and changes the predicate to make the failure pass.

```clever
fun branchRoundTrip(seed: U64): Bool {
    val lo = fromMachine(-100)
    val hi = fromMachine(100)
    var steps = Buf<Branch>()
    steps.push(Branch(Action.Clone,0,1,wide(lo,hi)))
    steps.push(Branch(Action.Number,1,0,wide(lo,hi)))
    steps.push(Branch(Action.Clone,1,2,wide(lo,hi)))
    steps.push(Branch(Action.Flag,0,1,wide(lo,hi)))
    steps.push(Branch(Action.Number,2,2,wide(lo,hi)))
    steps.push(Branch(Action.Number,1,3,wide(lo,hi)))
    val g = Plan(steps,4,Buf<Buf<U64>>())
    var root = stream(seed)
    val values = g.sample(root.child(false)) ?: return false
    val blob = g.blob(values)
    val restored = g.inspect(blob) ?: return false
    g.values(values) == g.values(restored) && g.blob(restored) == blob &&
        branchFails(restored,fromMachine(-300),fromMachine(301),true) &&
        !branchFails(restored,fromMachine(302),fromMachine(302),false)
}
law childReplay(seed: U64): branchRoundTrip(seed)
```

```sh
clever test worker.clvr --law childReplay --n 12 --seed 42
```

The worker accepts up to 1,024 steps with at most 100 levels of nesting.
Generation and replay support interleaved Boolean and integer draws.
Shrink a single integer or a pair at the end of a chain, or one integer
in each of two root children.
The following comparison matched 646 histories, including 322 child
tape compression cases. Run from `properties/` after building the worker.

```bash
python report_matrix.py reports/{v-streams,stream-mutations,branch-blocks-before,branch-blocks,branch-probe}.json \
  --worker clever ../implementations/clever/worker --out /tmp/clever-branch-check.json
python clone_prefix.py --worker clever ../implementations/clever/worker --out /tmp/clever-branch-prefix.json
```

### Shrink two child draws

The `pairShrink` law fails when the sum reaches 17. At seed 42 with a
budget of 32 it checks three schedules. Each case replays the final tape
and passes after the threshold increases to 18.

| Schedule | Minimum in callback order | Callbacks |
| --- | --- | ---: |
| Two draws from one child | 0, 17 | 82 |
| Two siblings drawn in reverse creation order | 17, 0 | 129 |
| Two draws from a grandchild with the second capped at 9 | 8, 9 | 167 |

The worker's self-test runs these examples. From `properties/` the
following command regenerates 204 fresh cases across the 17 pair and
sibling families. All 204 matched. The replay check reproduced 146
failures and passed 146 changed predicates, skipping 58 nonfailures.

```bash
pairs=()
for family in $(python -c 'import json; print(*(b["family"] for b in json.load(open("reports/erlang-pairs.json"))["batches"]))'); do
  pairs+=(--family "$family")
done
python differential.py "${pairs[@]}" --vary-budget --seed 1452612 --cases 12 \
  --out /tmp/clever-pairs.json --worker ../implementations/clever/worker
python recheck.py /tmp/clever-pairs.json --replay-only --check-fixed --exact-blob \
  --worker ../implementations/clever/worker
```

## Recursive binary trees

`TreeSpec(depth, leaves, lo, hi)` limits the depth, leaf budget and
signed 64-bit integer range. The worker accepts depths through 64 and
leaf budgets through 1,024. `TreeSpec.draw` returns a preorder value.
A fork introduces two children. A leaf carries one integer. The separate
choice tape retains every attempt, including subtrees discarded after
exceeding the leaf budget. `TreeSpec.inspect` replays that tape.

For example, seed `15998078693349660331` with depth two, eleven leaves
and bounds −3 through 3 first draws −2. A retry discards this leaf.
The callback sees the pair `[3, 0]`. Replaying only the pair would lose
the earlier choices. The `recursiveMarkers` law checks the retry and
the distinction between a missing ordinary finish and an omitted forced
stop. The `recursiveChoices` law checks shape, bounds and replay on 64
seeds in the native self-test. Recursive failure shrinking remains open.

From `properties/`, the following checks matched 128 varied-budget
histories and 64 additional programs with leaves near signed integer
boundaries. Independent replay passed for all 192 programs and the
eleven marker probes. These checks compare decompressed tape records.

```bash
worker=../implementations/clever/worker
python differential.py --family tree --family tree-budgets --family tree-capacity --family tree-limits \
  --vary-budget --cases 32 --seed 1452672 --out /tmp/clever-trees.json --worker "$worker"
python tree_integers.py --seed 1452679 --cases 64 --worker "$worker" --out /tmp/clever-tree-integers.json
python tree_replay.py /tmp/clever-trees.json --worker "$worker"
python tree_replay.py /tmp/clever-tree-integers.json --worker "$worker"
python tree_markers.py --worker clever "$worker" --out /tmp/clever-markers.json
```

## Structured generators

The worker composes tuples, branches and sequences with integer, Boolean,
affine, constant, sample and binary tree children. It also draws distinct
integer sequences and sorted sets. A branch records its index before the
selected child. A copied integer goes through the destination's map, so
two affine children can return different values from the same raw choice.

Run `./worker --self-test` to exercise `structuralChoices`. This law
distinguishes a numeric string from an integer, checks a mapped branch
and preserves 9,007,199,254,740,993 in a set. It also checks that four
duplicates interrupt the minimum draw of a two-element unique sequence
without spending a valid-case slot.

Composition accepts up to 100 levels and 1,024 parts, elements or samples
per container, subject to the worker's heap limit. An integer child can use
a signed or unsigned 64-bit interval. Affine inputs and outputs must fit
signed 64-bit bounds. Structured failure
shrinking and replay remain open.

From `properties/` the fresh campaign matched all 336 programs. The
historical comparison also matched all 848 programs, including the
recursive tree histories that use the same mutation scheduler.

```bash
worker=../implementations/clever/worker
families=()
for f in product branch records mixed-records nested nested-limits tuple-copies affine-copies \
         nested-alias-paths alias-branches unique set unique-precision unique-pressure; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --vary-budget --cases 24 --seed 1452682 \
  --out /tmp/clever-shapes268.json --worker "$worker"
python report_matrix.py reports/{v-shapes,v-shapes-long,clever-trees}.json \
  --worker clever "$worker" --out /tmp/clever-shapes-history.json
```

## Addresses and UUIDs

The first 12 hex digits of a version 4 UUID come from the raw high
word. The next digit must be 4. The first digit of the low word must
be 8, 9, a or b. This law checks the formatted digits and verifies
that both raw choices were recorded.

```clever
fun versionFour(seed: U64): Bool {
    var root = stream(seed)
    var child = root.child(false)
    val trial = child.uuid(4,false) ?: return false
    val bytes = trial.value.share().utf8
    bytes.len == 32 && bytes[12] == 52u8 && (bytes[16] == 56u8 || bytes[16] == 57u8 ||
        bytes[16] == 97u8 || bytes[16] == 98u8) && trial.nodes.len == 2
}
law uuidVersionFour(seed: U64): versionFour(seed)
```

Run `clever test worker.clvr --law uuidVersionFour --n 12 --seed 42`
or use the native self-test above. The `addressEdges` law covers nil
handling, mixed families, network alignment and a singleton address.

Call these methods on a child case. Each trial has a formatted `value`
and a list of serialized choice `nodes`.

| Method | Result |
| --- | --- |
| `ipv4()` | Four dotted octets, including special-use networks |
| `ipv4Network(base,prefix)` | A dotted address in an aligned network. Invalid arguments return `null`. |
| `ipv6(mixed)` | 32 lowercase hex digits, or a dotted IPv4 address when mixed generation selects IPv4 |
| `uuid(version,allowNil)` | 32 lowercase hex digits. Use 0 for arbitrary UUIDs or 1 through 5 for a fixed version. Only version 0 permits nil. Invalid settings return `null`. |

Address support covers generation. Failure shrinking and tape replay remain
open. From `properties/`, compare the formatted draws, raw fields and
unsigned tuple controls with the oracle.

```sh
python report_matrix.py reports/address-law-*.json --worker clever ../implementations/clever/worker --out /tmp/clever-addresses.json
python differential.py --family ipv4 --family ipv4-boundaries --family ipv6 --family uuid --vary-budget --cases 32 --seed 1468296 --out /tmp/clever-address-fresh.json --worker ../implementations/clever/worker
```

The first command matched all 288 histories across nine reports. The
second matched 32 new programs in each of the four address families.
The Clever law runner exercised 238 inputs for `uuidVersionFour`.

## Keep the binary64 choice when drawing a binary32 value

A trial stores two IEEE bit patterns as unsigned words. `raw` is the
binary64 choice on the tape. `value` gives the public result widened to
binary64. Recover the number with `F64.fromBits(trial.value)`. Checking
the words catches sign changes at zero and altered NaN payloads.

```clever
fun floatRoundTrip(seed: U64): Bool {
    var root = stream(seed)
    val inf = F64.fromBits(INF64)
    for (i in 1u64 until 3u64) {
        val domain = floats(32*i,-inf,inf) ?: return false
        val t = domain.drawFloat(root,false)
        val replay = domain.inspectFloat(t.blob()) ?: return false
        if (replay.raw != t.raw || replay.value != t.value) { return false }
    }
    true
}
law floatTape(seed: U64): floatRoundTrip(seed)
```

Use `./worker --self-test` for this law and `floatBoundaries`. The latter
checks a binary32 halfway point, the next binary64 value, a signaling
NaN payload and the exclusion of signed zero. The float API supports
generation and replay. Float shrinking remains open.

The worker accepts `lo_open` and `hi_open` on the corresponding finite
endpoints. This example draws the smallest positive binary32 value.
Excluding negative zero also excludes positive zero.

```json
{"program":{"kind":"float","width":32,"lo":-0.0,"lo_open":true,"hi":1.401298464324817e-45},"seed":42,"budget":1}
```

From `properties/` run these checks in Bash.

```bash
worker=../implementations/clever/worker
python report_matrix.py reports/float-{open,edge}-{closed,lower,upper,both}.json --worker clever "$worker" --out /tmp/clever-open.json
python float_bounds.py --worker clever "$worker" --out /tmp/clever-bounds.json
python float_rounding.py --worker clever "$worker" --out /tmp/clever-rounding.json
```

## Keep the same recording after replay

Read the first 50 numbers of a 93-item recording. The new list has fewer
items, yet its compression header needs an extra step. The longest code
in that header would take eight bits. Clever adjusts the code lengths
to fit the seven-bit limit.

The [limitedHeader law](worker.clvr) uses a shorter example with 36 numbers.
It reads a saved list, writes a new recording and compares every byte.

```sh
clever test worker.clvr --law limitedHeader --n 1
```

Expect one passing law. Checking only that the list decodes would miss
a change to the compressed bytes.

## How far back can a recording copy?

Imagine writing the eleven letters `ABCDEFGHIJK` twice, with the second
copy starting 4,050 bytes after the first. The entire recording, including
the integer header, takes 4,096 bytes before compression. The writer can
replace the second occurrence with a pointer back to the first.

Run the [distantCopy law](worker.clvr) from the package directory.

```sh
clever test worker.clvr --law distantCopy --seed 42 --n 1
```

Expect one passing law. The example decodes the original 72-character
recording, checks the body length and writes it again. Saving the body
uncompressed would preserve the number but fail the last comparison.

## Which prices belong to the receipt?

A scanner records `[2, 3, 4, 8]`. The first number says to read two
prices. The final 8 is a leftover. Does the bill reach seven?
Run this from the package directory after building the worker.

```sh
./worker <<'EOF'
{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":8,"sized":true,"fail_at":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
EOF
```

Look for `"draws":[2,3,4]`. The worker uses `inspectList` to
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
