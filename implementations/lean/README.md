# Native Hegel subset for Lean

## Inspect a failed assertion

Draw a natural number through 100. A value of 12 already contradicts the claim
that every draw is smaller.

[Checks](#checks)

```lean
import Hegel
open Hegel Hegel.Property

def small : Property Unit := do
  let n ← forAll (Gen.int 0 100)
  assertThat (n < 12) "threshold"

def main : IO Unit := do
  let r ← check "small" small {seed := some 7, maxExamples := 100}
  if let some failure := r.failures[0]? then
    let evidence ← replay failure.blob small
    IO.println (reprStr evidence.annotations)
```

### What to expect

The example passes the failure blob back to the same property and prints its
annotations. The assertion text identifies the failing check.

---

**Native adaptation.** This frontend retains upstream code and runs on a local engine.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

Lean 4.37.1 and Lake, tested on Linux x86-64 with zlib development headers.
The generator, random streams, mutation, shrinking, replay, reporting and
worker are written in Lean. The C adapter only passes buffers to zlib.
No Rust engine or reference package is needed to build or run the library.

## Checks

```bash
lake test
lake build checker
.lake/build/bin/checker ../../fixtures/*.json ../../fixtures/oracle/*.json
cd ../../properties
w=../implementations/lean/.lake/build/bin/checker
python recheck.py reports/lean-{scalars,seam,wide-failures,counted-before,counted,sized}.json --replay --check-fixed --worker "$w"
python recheck.py reports/{swift-scalars,odin-scalars-before,haskell-scalars-third,bounded-integral-before,odin-affine-before,odin-affine-mapped}.json --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
python differential.py --control --family integer --cases 16 --seed 372099174 --out /tmp/control.json --worker "$w"
```

The checker reads JSON lines without file arguments. Frozen verification
matched 739 runs, 25,261 callbacks and 198 failure replays, with
zero skipped runs. The six Lean reports matched 2,560 generated cases,
one reduction, 464 independent replays and 464 changed thresholds. Historical reports matched on 4,928 generated and
five reduced cases. The prefix campaign covers 64 raw, compressed and
malformed inputs. The last command deliberately perturbs results and
detected nine differences. The [campaign notes](../../properties/README.md)
give fresh seeds and the [findings](https://yrashk.com/aufheben/findings.html) cover F90–F93.

The native tests exercise registered properties, replay tokens, 32 nested scalar and 32 list
threshold searches with changed predicates, 64 wide signed tape round trips,
health checks, rejected inputs, reflection, zero probes, dynamic bounds
and the difference between mutation and explicit replay.

## Structural choices and replay

`Gen.withSpan` registers the interval of primitive choices consumed by
a generator. Repeated labels make whole intervals eligible for copying
after ten passing cases. The portable worker derives labels from child
types and order. A repeated sample consumes a primitive index even when
it has just one possible value. See the [initial campaign](../../properties/reports/lean-spans-before.json)
and the F158 regression in [Tests.lean](Tests.lean).

```lean
def distinct : Property Unit := do
  let xs ← draw (Gen.uniqueArray (Gen.int 0 3) 2 5)
  assertThat (xs.size >= 2 && xs.size <= 4 && xs.toList.eraseDups == xs.toList)
    "distinct integers"
```

`Gen.uniqueArray` retains first occurrence order. Duplicate retries stay
on the choice tape. `Gen.selectMap` samples positions without replacement
and runs a generator on each selected element before the next selection.
The optional ordered flag restores population order for subsequences.
Exhausted generator filters interrupt the callback. A failed assumption
in the property still counts as a rejection.

Run in Bash from `properties/` with the pinned oracle, SBCL on PATH and
the five workers built.

```bash
b=../implementations
w=$b/lean/.lake/build/bin/checker
hs=$(cd "$b/haskell" && cabal list-bin exe:check)
python differential.py --family product --family records --family nested --family nested-limits --family nested-alias-paths --family branch --family alias-branches --family mixed-records --family set --family unique --family unique-pressure --family unique-precision --cases 72 --vary-budget --seed 1451821 --out /tmp/l182fixed.json --worker "$w"
python differential.py --family permutation --family subsequence --family repeated-populations --family flatmap --family dict --family dict-capacity --family filter --family filter-boundaries --family discard --cases 64 --vary-budget --seed 1451822 --out /tmp/l182b.json --worker "$w"
python differential.py --family list --family list-boundaries --family list-precision --family list-saturation --family palette --family fixed-vector-copies --family flags --cases 72 --vary-budget --seed 1451823 --out /tmp/l182c.json --worker "$w"
python recheck.py reports/lean-spans-before.json --worker "$w"
python recheck.py /tmp/l182fixed.json /tmp/l182b.json /tmp/l182c.json reports/{swift-nested-before,java-nested-limits,unique-pressure,clojure-flatmap-before,cpp-dict-before,java-dict-capacity,repeated-populations,zig-filter-before}.json --worker "$w" --worker "$hs" --worker "$b/sbcl/worker.sh" --worker "$b/zig/zig-out/bin/worker" --worker "racket $b/racket/worker.rkt"
# Deliberate corruption. Expect a nonzero exit.
python differential.py --family nested --family unique-precision --family filter --cases 16 --control --budget 12 --seed 1451824 --out /tmp/l182ctrl.json --worker "$w"
python recheck.py /tmp/l182ctrl.json --worker "$w"
```

The first nested campaign found 127 discrepancies. All 864 programs and
seven reductions matched after fixing the grouping. Lean detected all
48 altered cases and matched their original inputs and three reductions
with the controls disabled.

## Scope

The target is the portable 0.53.8 behavior. The original frontend pins
0.43.1. Supported paths include arbitrary-precision bounded integers,
probability-weighted Booleans, affine maps, dependent integer draws,
nested tuples and lists, bounded binary trees, branches, unique collections, positional sampling,
filters, dependent Boolean lists, counted sequences,
assumptions, scalar reduction, counted integer reduction and list sum
reduction. Replay limits include 16 MiB of
raw data, 2^20 choices and 65,536 bytes per integer.

General multi-choice shrinking, arbitrary recursive branching, float and text shrinking, databases,
multiple failures and target search remain open. Variable-size collections
and the settings and reporting surfaces are partial. Some settings are
rejected and some fields are metadata only. Derandomization without a
seed uses zero. The portable recipe parser accepts up to 33 levels and
explicit size bounds through 1,024.

## Attribution

Adapted the generator, arbitrary instances, settings, property and test APIs
from [Alok Singh's MIT-licensed binding](https://github.com/alok/hegel-lean/tree/541e32b510be1ac99050ac752e857ca4d4d4c59b).
Hegel/Replay.lean, Hegel/Diff.lean, Hegel/Report/Types.lean and both files
in Tests/ are preserved from that revision. See [LICENSE](LICENSE),
[Hegel's notice](LICENSE.hegel) and the [expm1 notice](LICENSE.expm1).

### Counted sequences

`Gen.countedIntegers hi sized` draws a length followed by that many
integers. With `sized`, the element bound is the upper count divided by
the positive length, rounded down. The reducer targets count predicates
with positive minima through ten and empty minima tested through an
upper count of 32. An explicit replay never fills missing choices.
Short dynamic DEFLATE blocks (48–8,192 bytes before compression) follow
[miniz_oxide 0.8.9](LICENSE.miniz). Other lengths use zlib.

Generation supports `hi` through 1,024. To see how replay handles a larger bound, run the checker from this directory after building it.

```bash
printf '%s\n' '{"op":"replay","program":{"kind":"counted","lo":0,"hi":2147483647,"sized":true,"fail_at":2},"blob":"AAMAAAAACgEAAAACAAoBAAAAAQAKBAAAAP///z8="}' | .lake/build/bin/checker
```

Expect `draws` of `[2, 1, 1073741823]` and a `fail` verdict because the
count reaches two. With `sized` enabled, the last reading is exactly at
the limit of `floor(2147483647 / 2)`. Change `hi` to `2147483645` and
replay rejects the same tape because the limit falls by one.

## Can a larger number take less space?

Move the highest set bit of a positive integer up by one byte. Its raw
recording grows by one byte. Its compressed recording gets **one byte
smaller**. Try it with the internal codec after building the package.

Save this as `Size.lean` and run `lake env lean Size.lean` in this directory.

```lean
import Hegel.Tape
open Hegel.Internal

def sample : Int := 0x01000100010001000100
def recording (bit : Nat) : ByteArray :=
  encodeRecords #[.integer (sample + sample * 2^8032 + 2^bit)]

#eval [8104, 8112].map fun bit =>
  let raw := recording bit
  (raw.size, (ShortDeflate.compress raw).map ByteArray.size)
```

| Highest bit | Raw bytes | Compressed bytes |
| ---: | ---: | ---: |
| 8,104 | 1,024 | 39 |
| 8,112 | 1,025 | 38 |

Lean prints `[(1024, some 39), (1025, some 38)]`. The compressor chooses
codes for each block from the frequencies of its symbols. An extra byte
can change the codes used elsewhere in the block. These lengths exclude
the format tag and Base64 wrapper.

Why compare the entire recording? Two streams can decode to identical
integers while encoding the compression header differently. The
[31-item example](Tests.lean) needs a code longer than seven bits before
the encoder redistributes lengths. Changing the tie order can change the
saved bytes even when the property sees the same numbers.

### Dependent integer draws

Two `Gen.int` draws set the bounds for a third. The runner picks a pair
of spans before checking their intervals. Copying one endpoint over the
other can leave just one legal third value. The [native test](Tests.lean)
checks callbacks 10 and 11 of [F141](https://yrashk.com/aufheben/findings.html#F141).
It also verifies that replay rejects the tape `[0, 0, 1]` since the last
value must be zero. This covers generation and strict replay. General
shrinking for dependent predicates remains open.

From `properties/` with the pinned oracle and the checker built, run

```bash
w=../implementations/lean/.lake/build/bin/checker
python recheck.py reports/dependent-compact-before.json --worker "$w"
python differential.py --family dependent --family dependent-edges \
  --family dependent-unsigned --family dependent-span --family dependent-compact \
  --cases 40 --vary-budget --seed 981337120 --out /tmp/lean-dep151.json --worker "$w"
```

The fresh campaign matched 200 generated inputs. The regression report
matched all 24 generated cases and one reduced witness.

### Shrinking and replaying integer list sums

For a variable-length list or a fixed pair, the worker supports a positive
failure threshold on the sum of integers drawn from zero to a common upper
bound. Lean evaluates the sum exactly. Other fixed lengths and signed
element ranges are outside this reducer's scope.

The [native tests](Tests.lean) check interrupted proposals, the final pair
and a five-element minimum whose sum is four. One regression checks the
164-call trace length and compares the saved failure blob. The self-hosted
property varies size bounds, seeds and thresholds, then replays each
minimum against both the failing predicate and a raised threshold.

The [fixed-pair regression](../../properties/reports/pair-order.json) uses
seed `8802065995614469676`, a budget of three and two integers in 0…9.
Failing when the sum reaches seven causes an improving sort. The next
sweep must promote sorting alone. The 37-event test checks that `[0, 1]`
precedes the two interrupted attempts with prefix `[7]` and the final
replay of `[0, 7]`.

From `properties/`, reproduce the saved cases and the varied-budget sum
campaign with the pinned oracle and the built worker.

```bash
w=../implementations/lean/.lake/build/bin/checker
python differential.py --family sum --family sum-span --family sum-nonempty --family sum-min-two --family sum-triplets --family sum-pairs --family sum-wide-pairs --family sum-byte-boundaries --family sum-continuation --family sum-required-triples --family sum-required-four --cases 48 --seed 1451871 --vary-budget --out /tmp/sf187.json --worker "$w"
python recheck.py reports/{list-minima-before,ruby-list-minima-before,list-minima-multiple}.json /tmp/sf187.json --replay --check-fixed --worker "$w"
python list_minima.py --worker "$w" --out /tmp/minfresh187.json --seed 1451873 --cases 64
python recheck.py /tmp/minfresh187.json --replay --check-fixed --worker "$w"
python recheck.py reports/{pair-limit,pair-cache,fixed-pair-wide}.json --replay --check-fixed --worker "$w"
```

The three saved minima reports and 528 varied-budget programs matched
636 generated histories, three reduced witnesses, 465 independent replays
and 465 raised thresholds. The separate minima check matched all 64 generated histories, replays
and raised thresholds. The pair reports matched 96 generated inputs and
19 witnesses, with 33 independent replays and 33 raised thresholds.

### List pass priorities

With seed 1451900 and three examples, the property fails when the sum of
three to five integers in 0 through 3 reaches 9. The [native regression](Tests.lean)
checks the 198 callbacks, the accepted deletion at callback 131, and the
six proposals that follow. Lean first tries `[3, 0, 3]`. It tries
`[1, 1, 1]` sixth. Both probes pass, so checking only the final minimum
would miss the ordering error.

Run `lake test` and `lake build checker`, then from `properties/` use

```bash
w=../implementations/lean/.lake/build/bin/checker
python list_replay.py --worker "$w"
python recheck.py reports/{list-multiple-high-before,list-minima-extra,list-extra-boundary,pair-cache,pair-limit,fixed-pair-wide}.json --replay --check-fixed --worker "$w"
```

On Lean 4.37.1, the seven replay checks passed and the worker matched
all 229 histories (208 generated programs, one reduction and 20 saved
witnesses), 88 independent replays and 88 raised thresholds.

## Binary trees

`Gen.binaryTree depth leaves leaf branch` draws leaves from `leaf` and
combines child results with `branch` from left to right. The portable
worker accepts depth 0 through 1,024 and leaf limits 1 through 2^64 − 1.
The native tests check depth and leaf count over 128 draws and exercise
replay regressions F166, F168 and F169.

From `properties/`, after building the checker, reproduce the 128 fresh
generation comparisons, 128 historical and 128 fresh replay checks, and
11 marker probes that passed on Lean 4.37.1.

```sh
w=../implementations/lean/.lake/build/bin/checker
python differential.py --family tree --family tree-limits --family tree-budgets --family tree-capacity --seed 1451980 --cases 32 --vary-budget --out /tmp/lean198fresh.json --worker "$w"
python tree_replay.py reports/haskell-trees.json --worker "$w"
python tree_replay.py /tmp/lean198fresh.json --worker "$w"
python tree_markers.py --worker lean "$w" --out /tmp/lean198markers.json
```

### Network addresses and UUIDs

`Gen.ipv4` and `Gen.ipv4In 0xc0000200 24` produce network-order
`UInt32` values. `Gen.ipv6` produces a 128-bit value as a `Nat`,
and `Gen.ipAddress` tags the family with `Sum UInt32 Nat`.
`Gen.uuid 4` sets the version and variant. `Gen.uuid 0 true` allows
nil. The default leaves bits unrestricted except for excluding nil.

Lean 4.37.1 passed the 128-example address property in `lake test`
and 256 fresh [generation comparisons](../../properties/reports/lean-addresses.json)
at seed 1452041 with 64 cases per family and varied budgets. The
checker matched 679 frozen runs, 23,402 callbacks and 198 replays
with 60 runs skipped. General address shrinking remains unverified.

### Bytes and strings

`Gen.binary 1 256` returns a ByteArray. `Gen.text 1 4 (some "a🙂")`
draws one to four Unicode scalar values. Without an alphabet it admits
all Unicode scalars. `Gen.character 65 90 "ascii" "" "Q"` omits Q.
The portable worker accepts lengths up to 1,024.

Lean 4.37.1 passed 128 native examples in the byte and text property,
320 fresh varied-budget programs across ten families at seed 1452056
and 707 frozen runs with 24,237 callbacks and 198 replays. The verifier
skipped 32 runs. General string shrinking remains unverified.

## Floating-point generation and replay

`Gen.float` accepts the pinned `Gen.FloatConfig`. For example,
`Gen.float {min := 0, max := 1, allowNaN := false, excludeMax := true}`
samples a half-open interval. `Gen.floatWidth 0.5 1.5 32` returns a binary32
draw widened to Lean's `Float`. The raw choice on the tape remains binary64.
Use `Gen.floatBits (width := 32)` to inspect the projected value as a
`UInt64` without canonicalizing NaNs. The worker uses this exact-bit API.

The first worker lost NaN signs and payloads when converting a Lean
`Float` back to bits. Four of 288 fresh programs diverged. At seed
1270680123051786851, budget 31 and width 32, callback 17 should produce
`fff8000000000000` but produced `7ff8000000000000`. The sampler now keeps
NaNs as raw words throughout sampling, projection, recording and replay.
Both reduced examples and all 288 programs matched after that change.

From `properties/` with hegeltest 0.6.1 and libhegel 0.53.8, run

```bash
w=../implementations/lean/.lake/build/bin/checker
python differential.py --seed 1452097 --cases 32 --vary-budget \
  --family float32 --family float64 --family float-adjacent --family float-bounds \
  --family float-extremes --family float-fraction --family float-normal-seam \
  --family float-subnormal --family float-zero --out /tmp/lean209.json --worker "$w"
python float_bounds.py --worker lean "$w" --out /tmp/lean-bounds.json
python address_replay.py reports/rust-floats.json --worker lean "$w" --out /tmp/lean-replay.json
```

On Lean 4.37.1, `lake test` passed, including 128 generated width checks,
a changed predicate, a changed bound and explicit signed-zero and NaN tapes.
The verifier matched 739 runs, 25,261 callbacks and 198 replays without
skips. All 864 standalone replay probes, 36 paired boundary checks and
384 singleton decimal endpoints matched. General float shrinking remains open.

## Unused text on replay

The [native probes](Tests.lean) replay a failing flag followed by
a text record containing a surrogate endpoint, 0x110000 or 0xffffffff.
Unused words are opaque. A draw that reaches these records reports an
overrun. A missing byte invalidates the tape even if the property
would fail on the flag.

## Cloned streams

`Gen.streams` numbers the current stream zero and appends each new child
in creation order. Draws are returned in execution order. The child gets
an independent random cursor with the parent’s distribution parameters.
The parent tape records a single nested entry for that child even if
another stream draws between two child operations.

```lean
import Hegel
open Hegel Hegel.Property

def nested : Property Unit := do
  let plan := #[StreamStep.clone 0, .clone 1, .int 2 0 10, .int 2 0 10]
  let #[.inl x, .inl y] ← draw (Gen.streams plan)
    | Hegel.Property.failure "unexpected stream draws"
  assertThat (x + y < 8) "sum"
```

Explicit replay consumes each child’s prefix independently. A missing
requested entry interrupts the case. The reducer handles an integer
or a pair below a chain of up to 100 children, plus two direct integer
siblings. Pairs need equal intervals or two zero lower bounds. Other
graphs retain the original failure tape. The worker uses generation
alone when a stream program omits `shrink`.

On Lean 4.37.1, `lake test` includes a self-hosted property that generates
thresholds and seeds, shrinks nested pairs and checks both the original
and changed predicate. The following commands matched 24 stream runs,
1,293 callbacks and 22 replays, followed by the shared 739 histories,
25,261 callbacks and 198 replays. Neither corpus skipped a case.

```sh
lake build checker
lake test
.lake/build/bin/checker ../../properties/fixtures/clone*.json
.lake/build/bin/checker ../../fixtures/*.json ../../fixtures/oracle/*.json
```

The [fresh comparison](../../properties/reports/lean-clones.json) uses
24 programs per stream family with varied budgets and seed 1452731.

## Why does sharing the limit change the result?

A meter trips at a total of 13. Keep the seed and budget fixed and
change only how the meter divides a limit of 10 between readings.

```sh
.lake/build/bin/checker <<'EOF'
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"fail_at":13}}
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"sized":true,"fail_at":13}}
EOF
```

Both runs draw a count of three. The first draws **7, 3, 3** and trips
the meter. With shrinking disabled, four confirmations and the final
event retain the same readings. Sharing the limit caps each reading at
`floor(10 / 3) = 3`. The second run draws **2, 1, 1** and passes.

To retain the first failure in a native test, set `phases := #[.generate]` in the test settings.

## Why keep one reading?

Suppose the meter should always read zero. Send this check to the worker.

```sh
.lake/build/bin/checker <<'EOF'
{"seed":38,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":true,"fail_at":1}}
EOF
```

The first packet `[3,1,10,4]` contains three readings totaling **15**.
An empty packet passes. Keeping just the first reading still trips the
meter, and changing that reading to zero makes the check pass. The final
`[1,1]` means one reading of **1**.

Change the seed to `275`. This time the readings are **7, 3, 3**.
Look for the two accepted steps. First the meter still trips on **7**
alone, then it still trips when the reducer lowers **7** to **1**.
The two interrupted `[7]` attempts between them treat 7 as a count
without any readings to follow it.

## When does an empty packet fail?

Try the meter example again with `"shrink":true`, `"fail_at":0`,
`"fail_through":13` and `"multiple_of":13`. The first packet still
contains **7, 3, 3**. Its total is 13. The reducer can remove every
reading because zero also passes the filter and falls inside the
failure window. The final draw `[0]` records just the count.

## Does the count belong in the total?

The saved choices are `[2, 3, 4, 8]`. Read the first number as an
instruction to take two readings. Their total is **7**. The spare 8
drops out of the new recording.

```sh
.lake/build/bin/checker <<'EOF'
{"op":"replay","program":{"kind":"counted","lo":0,"hi":8,"fail_at":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":8,"fail_at":7,"fail_through":7,"multiple_of":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
EOF
```

The count check passes because 2 is below 7. The total check fails
at exactly 7. Both return `[2, 3, 4]` and the same shorter recording.
Change `multiple_of` to 2. The odd total now fails the filter, so the
worker reports an error before checking the failure window.

`Gen.countedIntegers 8 true` includes the count in the first slot.
Use `(xs.extract 1 xs.size).foldl (· + ·) 0` to add the readings.
