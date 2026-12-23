# Native Haskell property testing

## Search only even bytes

Generate an unsigned byte and discard odd draws with `assume`. Check whether
every remaining value is below 17.

[Verification](#verification)

```haskell
{-# LANGUAGE OverloadedStrings, ImportQualifiedPost #-}
import Data.Function ((&))
import Hegel qualified as H
import Hegel.Gen qualified as G

example :: IO H.Report
example = H.check H.def { H.seed = Just (H.SeedFixed 19) } $ do
  x <- H.forAll (G.word8 & G.min 0 & G.max 255 & G.build)
  H.assume (even x)
  H.assert (x < 17) "threshold"
```

### What to expect

Run `example` and inspect the report. The smallest even counterexample is 18.
The odd value 17 can never reach the assertion.

---

**Native adaptation.** This frontend retains upstream code and runs on a local engine.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

The Cabal package exposes a subset of [Mercury's Zizek API](https://github.com/MercuryTechnologies/zizek/tree/603eec1c70f4f6e1e445cdf0847c6723fd63997e).
The search, randomness, choice tape and property runner execute in Haskell.
The worker uses Aeson, fallback compression uses zlib, and the sampler calls the system
math library for binary64 log2. It needs no Hegel C library or external engine.
See the separate [original baseline](../../baselines/reports/haskell.json)
and [bounded builder comparison](../../baselines/reports/bounded.json).

The example needs OverloadedStrings and ImportQualifiedPost. The report
contains the failing draw 18 and a replay token. Pass that token and the
same property to `H.replay`. The token envelope preserves Zizek's version
and hex origin fields. The native version is `aufheben-haskell-0.1`.
Public replay rejects incompatible versions. The worker uses the raw
portable blob interface separately, including prefix consumption.

## Collections

The native extension `G.list lo hi element` takes inclusive length bounds.
Use `G.oneOf` for alternative generators and `G.sampledFrom` for values.
Wrap a composite generator with `G.grouped` to let the engine copy a
complete record between occurrences with the same label.

```haskell
pairs :: G.Gen [(Bool, Integer)]
pairs = G.list 0 4 (G.grouped "pair" ((,) <$> G.build G.bool <*> G.integer 0 9))
```

The portable worker derives labels from generator structure. It records
length decisions separately from element spans. A fixed-length list has
no length decisions. Generated copies may shift a choice into an
incompatible slot, which the engine repairs. Replay rejects that change.

`G.uniqueList 2 4 (G.integer 0 3)` returns distinct elements in first-draw
order. `G.set` takes the same arguments and returns a `Data.Set.Set`. Both
require an `Ord` instance. Rejected duplicates remain in the choice tape.
When retries run out below the minimum, the generator interrupts that
case. After reaching the minimum it stops with the elements already
drawn. A fixed length omits all continuation markers. The Haskell API
accepts arbitrary element generators, so an impossible minimum can reach
the filter health check. The Python frontend can reject impossible
integer bounds during construction.

## Verification

Tested with GHC 9.12.2 on Linux x86-64. Run from this directory

```bash
cabal build exe:check
cabal test --test-show-details=direct
w=$(cabal list-bin exe:check)
"$w" ../../fixtures
"$w" ../../properties/fixtures
```

The four verifier counts are complete runs, callbacks, independent
failure replays and skipped runs. The verifier matched 739 runs,
25,261 callbacks and 198 replays without skips, plus 24 clone runs,
1,293 callbacks and 22 replays in the second directory. The 70 Hspec
examples include all three unchanged BasicProperties tests, 12
[Zizek floating-point examples](test/FloatProperties.hs) and 55 local tests. These cover child streams, nested threshold checks, typed bounds,
token round trips, divergence, invalid tapes, exhaustion, whole-pair mutation,
distinct integers beyond 64 bits, duplicate retries, list replay and the
[F81–F85 regressions](https://yrashk.com/aufheben/findings.html#F81).

With the pinned oracle environment and the same Bash session

```bash
cd ../../properties
python recheck.py reports/{haskell-scalars-second,haskell-scalars-before,bounded-integral-before,erlang-scalars,byte-window,elixir-scalars,clojure-scalars,clojure-int32,ocaml-scalars,ocaml-scalars-before,ocaml-shrink,ocaml-shifted-divisible,ocaml-shifted-divisible-second}.json --worker "$w"
python recheck.py reports/haskell-scalars-third.json --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
python differential.py --family bounded-integral --family integer-byte-window --family integer-tag-window --family boolean --family probability-mantissa --family probability-neighbors --family probability-half --family integer --family integer-tails --family integer-landmarks --family unsigned64 --family bigint --family shifted-divisible --family mapped-window --family exhausted --family sparse --cases 96 --vary-budget --seed 7722919837561019126 --out /tmp/haskell-scalars.json --worker "$w"
# Deliberate forced-flag corruption, expect exit 1
python differential.py --control --family integer --cases 16 --seed 372099174 --out /tmp/haskell-control.json --worker "$w"
```

The first three Haskell reports preserve failures on successive seeds
7802091607820194394, 16689611737065845012 and 1237867139032028174.
The [fourth campaign](../../properties/reports/haskell-scalars.json)
matched all 1,536 new programs in 16 families. Mixed replay checked 21
raw and 43 compressed tapes with prefix and malformed controls. The
negative control detected nine mismatches and reduced the first to 0…5.

## Dependent integer draws

After drawing two integers, draw a third from the interval between them.
Generation checks bounds only on the selected pair before copying. It can
repair a later choice if copying an endpoint narrows the interval.
The [native test](test/Spec.hs) checks callbacks ten and eleven and
verifies that replay rejects a stale third choice as `ReplayOverran`.

From `properties/` with the worker above, all 320 fresh programs and the
24 historical cases plus one reduction matched the oracle.

```bash
python differential.py --family dependent --family dependent-compact \
  --family dependent-span --family dependent-edges --family dependent-unsigned \
  --cases 64 --vary-budget --seed 64813590 --out /tmp/dephs151.json --worker "$w"
python recheck.py reports/dependent-compact-before.json --worker "$w"
```

## Collection campaigns

Use the same worker and oracle environment in `properties/`, with SBCL
and Racket on PATH. The last differential command deliberately changes
choice flags and is expected to exit with status 1.

```bash
python differential.py --family list --family list-boundaries --family list-precision --family list-saturation \
  --family fixed-vector-copies --family flags --family palette \
  --cases 128 --vary-budget --seed 7351701 --out /tmp/hs171a.json --worker "$w"
python differential.py --family product --family tuple-copies --family records --family nested --family branch \
  --family alias-branches --family nested-alias-paths --family mixed-records --family nested-limits \
  --cases 128 --vary-budget --seed 7351702 --out /tmp/hs171b.json --worker "$w"
python recheck.py /tmp/hs171{a,b}.json reports/{sbcl-records-before,sbcl-prefix-before,java-list-precision,zig-product-before,dependent-compact-before}.json \
  --worker "$w" --worker "racket ../implementations/racket/worker.rkt" --worker ../implementations/sbcl/worker.sh
python recheck.py reports/{erlang-sum-before,elixir-list-before,elixir-deletion-before,sum-continuation-before,sum-required-triples-before,sum-pairs-before,sum-triplets-fresh,java-sums-fixed,java-sum-bytes,elixir-scalars,haskell-scalars-third}.json \
  --replay-only --check-fixed --worker "$w"
python differential.py --family list-saturation --family product \
  --cases 24 --vary-budget --seed 7351703 --control --out /tmp/hs171ctrl.json --worker "$w"
python recheck.py /tmp/hs171ctrl.json --worker "$w"
```

The two fresh campaigns matched 2,048 cases across 16 families.
Including historical cases, all three paths matched 3,048 generated
inputs and nine reductions. The control detected 24 altered list flags
and ten altered tuple flags. All 48 unmodified inputs and two reductions
matched on recheck. The strict replay command matched 1,478 scalar
and list failures and 1,478 changed predicates, skipping 2,627
nonfailures. For each changed predicate it checked the complete passing
event and the consumed tape.

## Distinct collection checks

From `properties/` with the worker above, the four families matched
192 fresh and 80 historical programs. The deliberate control removed
one duplicate attempt while preserving the result in each of 16
cases. All 16 alterations were detected. All original inputs and one
reduction matched with corruption disabled.

```bash
python differential.py --family unique --family set --family unique-precision --family unique-pressure --cases 48 --vary-budget --seed 7351811 --out /tmp/hs181a.json --worker "$w"
python recheck.py /tmp/hs181a.json reports/unique-pressure.json --worker "$w"
# Deliberate duplicate removal, expect exit 1
python differential.py --family unique-precision --control --cases 16 --budget 12 --seed 7351812 --out /tmp/hs181ctrl.json --worker "$w"
python recheck.py /tmp/hs181ctrl.json --worker "$w"
```

## Positions and retries

`G.permutation xs` and `G.subsequence lo hi xs` sample positions without
replacement. Equal values at different positions can both appear.
A subsequence restores the input order. `G.dictionary lo hi keys values`
takes distinct keys and a value generator, drawing each value immediately
after its key. Reaching the end of the population consumes no extra stop
marker.

`G.suchThat gen odd` tries up to three draws before interrupting a case.
All attempts remain visible to the observer. The worker's filter checks
a positive divisor. Dependent generators use the native `Gen` monad.
For example, this draws a length and then exactly that many flags.

```haskell
sized :: G.Gen (Integer, [Bool])
sized = do
  n <- G.integer 0 8
  xs <- G.list (fromInteger n) (fromInteger n) (G.build G.bool)
  pure (n, xs)
```

Run from `properties/` in Bash using the worker above.

```bash
python differential.py --family permutation --family subsequence --family repeated-populations --family flatmap --family dict --family dict-capacity --family filter --family filter-boundaries --family discard --cases 64 --vary-budget --seed 7351821 --out /tmp/hs182a.json --worker "$w"
python recheck.py reports/{clojure-flatmap-before,cpp-dict-before,java-dict-capacity,repeated-populations,zig-filter-before}.json --worker "$w"
# Deliberately hide a rejected filter attempt. Expect exit 1.
python differential.py --family filter --cases 16 --control --seed 7351822 --out /tmp/hs182ctrl.json --worker "$w"
python recheck.py /tmp/hs182ctrl.json --worker "$w"
```

All 576 fresh and 452 historical cases matched, including five additional
historical reductions. The control detected 16 of 16 altered traces.
All 16 original traces and one reduced input matched on recheck.

## Scope and attribution

The adapter selects the smallest fitting Int or Word builder, then uses
the additional `G.integer lo hi` for ranges wider than 64 bits. Run
coverage includes booleans, weighted booleans, bounded and wide integers,
affine maps, dependent integer draws, rejection, nested lists, tuples,
sampling, branches, ordered distinct lists, sets, filters, dependent lists,
permutations, subsequences, dictionaries, counted sequences, IP addresses,
UUIDs, floating-point numbers, bytes and text. List sum failure blobs can
be replayed and checked against changed predicates. The worker runs sum searches
for fixed pairs and variable lists of integers from zero through a common upper bound.
General shrinking of multiple draws, floats and text remains open.
General recursive and stateful generators, targets, databases, concurrent
properties, multiple failures and rich reporting remain open. Origins
currently group by exception type. Replay runs once. The configured
generation phases support Generate alone and Generate with Shrink.
Stats count local callback outcomes. Full Zizek API and test parity
remain open.

Zizek copyright 2026 jkachmar. Hegel.Replay, Hegel.Internal.Replay,
Hegel.Seed and test/BasicProperties.hs are unchanged files from the
pinned revision. The API declarations follow that project's
[MPL-2.0 license](LICENSE). The test support module supplies a local
adapter for the report subset. See [Hegel](LICENSE.hegel) and
[SunPro](LICENSE.expm1) for algorithm attribution.

## Historical evidence

The first recheck command matched 11,696 generated cases and five
reductions. The third Haskell campaign added 1,536 cases and one
time-limited reduction. All matched after the individual pass fix.
Counts include historical reports with overlapping seeds. The
[findings log](https://yrashk.com/aufheben/findings.html#F85)
also records a smaller independent witness.

## Fixed integer pairs

Use `G.list 2 2 (G.integer 0 9)` to draw two integers. With the property
`H.assert (sum xs < 12) "sum"` the native tests reduce a failure to
`[3,9]`. They also check the repeated interrupted deletion, the reuse of
an earlier failing probe and the limit of 500 improvements. From
`properties/` with the pinned Python oracle and `w` set to the absolute
worker path, run

```bash
python differential.py --family fixed-pair-sum --family fixed-pair-bytes --family fixed-pair-wide --cases 48 --vary-budget --seed 1451878 --out /tmp/hs187.json --worker "$w"
python recheck.py reports/{pair-cache,pair-limit,zig-pair-limit-before,fixed-pair-before,fixed-pair-fresh,fixed-pair-wide,fixed-pair-bytes}.json --worker "$w" --replay --check-fixed
```

All 144 fresh programs matched. Historical checks matched 992 generated
inputs, four reductions and 19 witnesses. The worker reproduced 581
failure blobs and passed the 581 changed predicates.

## Variable integer lists

With `G.list 2 10 (G.integer 0 1)`, a property that requires a zero
sum can reduce to `[0,1]`. The native tests verify two consecutive
interrupted attempts at a single remaining element and check the
number of interrupted probes with minimum lengths three through five.
The campaign below matched 980 generated programs and eleven reductions,
including 767 failure replays and 767 changed thresholds. Run from
`properties/` with the same worker path.

```bash
python recheck.py reports/{clojure-bisection-before,zig-deletion-before,elixir-list-before,sum-required-triples-before,sum-pairs-before,sum-continuation-before}.json --worker "$w" --replay --check-fixed
```

These checks cover sum predicates. Other predicates and reductions
over nested generators require separate evidence.

### Repeated choices in required lists

The [larger minimum campaign](../../properties/README.md#required-list-elements-and-repeated-choices)
checks 88 generated programs and two reductions with three to five
required integers. All 90 traces, independent failure replays and
changed thresholds matched. The smallest examples include three
identical interruptions before the engine finishes shrinking.

### Shrink pass order after deletion

At seed 1451900 with a three-case budget, the sum threshold 9 for
`G.list 3 5 (G.integer 0 3)` produces 198 callbacks. After accepting
`[3,3,3]`, the reducer probes `[3,0,3]` before trying `[1,1,1]`.
The [native regression](test/Spec.hs) checks that order.

From `properties/` with the worker path above, run

```bash
python recheck.py reports/{list-multiple-high-before,list-minima-extra,list-extra-boundary,pair-cache,pair-limit,fixed-pair-wide}.json --replay --check-fixed --worker "$w"
python list_replay.py --worker "$w"
```

GHC 9.12.2 matched all 229 histories, 88 independent replays and 88
raised thresholds. All seven focused replay checks passed. The
[additional 104 programs](../../properties/README.md#checking-list-callbacks-across-workers)
also matched, with 61 replays and 61 changed predicates.

## Binary trees

`G.binaryTree depth leaves leaf combine` draws a binary tree with inclusive
depth and leaf limits. For example, `G.binaryTree 5 7 (pure (1 :: Int)) (+)`
counts the leaves. The worker constructs a nested array by combining
left and right values in draw order. The root span includes every
abandoned attempt. Recorded retry markers take precedence during replay.
Tests also change the failing predicate to check that a discarded first
leaf cannot satisfy it. This covers binary generation and replay.
General recursive shrinking remains open.

## Counted integer draws

The local extension `G.counted 6 True` draws an integer from zero through
six, then returns that many integers. The first choice is the length.
Each element ranges from zero to six divided by the length, rounded down.
With `False` the element bound stays at six.

```haskell
multipleOfThree :: H.Property ()
multipleOfThree = do
  xs <- H.forAll (G.counted 6 True)
  H.assume (length xs `mod` 3 == 0)
  H.assert (null xs) "multiple of three"
```

At seed 55 with 32 cases the smallest failing list is `[0,0,0]`.
Its tape begins with the count three, followed by the three zeros.
The [tests](test/Spec.hs) exercise the replay token, a changed predicate
and the order of duplicate reductions at seed 16. Use one counted
sequence and a predicate on the count alone. Generation supports maxima
through 65. Shrinking a positive minimum requires a maximum through ten.

### Why does changing the maximum break replay?

Try the recording `AXicY2YAAi5GIMEEoRghlCIAAlUASQ==`. It holds a count
of two followed by the values 1 and 33. Replay can use a maximum above
the generation limit because the recording already supplies the count.

In the property, `H.forAll (G.counted 66 True)` returns `[1,33]`.
The [replay example](test/Spec.hs) uses `R.replayBlob` and checks for
`H.Diverged` when the last choice no longer fits.

Lower the maximum to 65 and the two elements can each use at most
`floor(65 / 2) = 32`. Replay rejects 33. It never rounds the value down.

Run the [shared checks](../../properties/README.md#counted-draws-and-replay)
from `properties/` with `w` set to the absolute path of the built executable.

```bash
python report_matrix.py reports/{sbcl-counted,rust-counted}.json --out /tmp/hs-counted.json --worker haskell "$w"
python counted_replay.py reports/counted-replay-shrunk.json --all-histories --worker "$w"
python counted_replay.py reports/counted-replay.json --worker "$w"
families=()
for family in $(python -c 'import json; print(*(b["family"] for b in json.load(open("reports/rust-counted.json"))["batches"]))'); do
  families+=(--family "$family")
done
python differential.py --seed 1452031 --cases 8 --vary-budget "${families[@]}" --out /tmp/hs-fresh.json --worker "$w"
python recheck.py /tmp/hs-fresh.json --replay --check-fixed --worker "$w"
```

GHC 9.12.2 matched all 432 saved cases across 18 families. All 64
saved shrink histories, 975 replay checks on shrunk examples and 1,799
checks on unshrunk examples passed.
The fresh campaign matched 144 additional histories, 84 independent
failure replays and 84 changed predicates.

## IP addresses and UUIDs

`G.ipv4` draws a `Word32` in network byte order. Use
`G.ipv4Network 0xc0000200 24` for the inclusive range from 192.0.2.0
to 192.0.2.255. The base address must be aligned with its prefix.
The /31 range includes both addresses and /32 has one possible result.

`G.ipv6` draws a nonnegative 128-bit `Integer`. For mixed input use
`G.ipAddress`, then pattern match on `G.IPv4` and `G.IPv6`. This keeps
IPv4 and IPv6 addresses with identical numeric values distinct.

`G.uuid (Just 4) False` draws two unsigned 64-bit words, then sets the
version and variant in the packed integer. Versions one through five
are supported. `G.uuid Nothing False` maps zero to one, while
`G.uuid Nothing True` allows an explicit nil branch. The worker formats
IPv4 as dotted decimal and IPv6 and UUIDs as 32 lowercase hexadecimal
digits. The original choices are retained for observation and replay.

From `properties/` with the built worker path in `w`, run

```bash
python recheck.py reports/{ipv4-before,csharp-uuid-before,ruby-addresses-fresh}.json --worker "$w"
python differential.py --family ipv4 --family ipv4-boundaries --family ipv6 --family uuid \
  --vary-budget --seed 1452032 --cases 48 --out /tmp/haskell-addresses.json --worker "$w"
```

GHC 9.12.2 matched 414 saved examples, two reduced cases and 192 new
programs. The [native tests](test/Spec.hs) check subnet alignment, both
address families, UUID bits, nil handling and a changed replay predicate.

### Byte strings and Unicode scalars

`G.binary 0 32` generates a strict ByteString. `G.text Nothing 0 32`
generates Text from the full Unicode scalar domain. Use
`G.text (Just "a🙂0") 1 8` to restrict the alphabet.
`G.characters 48 90 127 "!" "Z"` generates one Char from the ASCII
range 48 through 90 with an additional exclamation mark and no Z.
Bounds are inclusive and lengths count bytes or scalars, up to 1,024.

A first campaign at seed 1452059 exposed two character filter discrepancies.
Including both 0 and 9 inside the range 0 through 64 left a duplicate
interval for 9. The reduced program with seed 2148698493665118744 and
budget one produced U+0005 instead of U+0004. Merging intervals from
the low end now absorbs both inclusions. The [test](test/Spec.hs)
checks the scalar and exact choice constraints.

GHC 9.12.2 matched all 480 generated histories after this change.
General string shrinking remains open. Use the checker built above,
with `w` set to its absolute path, from `properties/`.

```bash
python differential.py --cases 48 --vary-budget --seed 1452059 \
  --family binary --family byte-lengths --family byte-plateau --family text \
  --family alphabet --family alphabet-order --family unicode --family unicode-seams \
  --family character-filters --family string-boundaries --out /tmp/hs205.json \
  --worker "$w"
```

All 320 standalone replay cases matched with raw and compressed tapes.
The check also removes the last choice when present and expects rejection.
Run from `properties/` with the same worker.

```bash
python address_replay.py reports/clojure-sized.json \
  --worker haskell "$w" --out /tmp/haskell-sized-replay.json
```

### Floating-point builders and replay

```haskell
unitInterval :: G.Gen Float
unitInterval = G.float & G.exclusiveMin 0 & G.exclusiveMax 1 & G.build

finiteValues :: G.Gen Double
finiteValues = G.double & G.disallowNan & G.disallowInfinity & G.build
```

Setting either endpoint excludes NaNs. Setting both excludes infinities.
The last setter for each endpoint determines whether it is inclusive.
The sampler keeps a binary64 choice on the tape even for `G.float`. At
seed 9 with a one-call budget, an unconstrained float uses a negative
binary64 choice outside the finite Float range. Its mantissa selects
a finite positive value before rounding. The native tests replay
`AAEAAAACNQXqTEdiT84=` and reject the same tape with a changed predicate.

The worker uses `G.floating` to observe the widened public projection and
keep exceptional binary64 payloads intact. The typed Float builder can
only expose the payload bits that fit in a Float. Both use the same
sampler and tape representation. General float shrinking remains open.

Run from `properties/` with the worker built above.

```bash
fams=()
for name in float32 float64 float-adjacent float-bounds float-extremes float-fraction float-normal-seam float-subnormal float-zero; do
  fams+=(--family "$name")
done
python differential.py "${fams[@]}" --cases 32 --seed 1452096 --vary-budget \
  --out /tmp/haskell-floats.json --worker "$w"
python float_bounds.py --out /tmp/haskell-bounds.json --worker haskell "$w"
python address_replay.py reports/rust-floats.json --out /tmp/haskell-replay.json --worker haskell "$w"
python mixed_campaign.py --seed 1452085 --cases 64 --unbounded --repeated --seams --worker "$w"
```

GHC 9.12.2 with hegeltest 0.6.1 and libhegel 0.53.8 matched 288 varied-budget
programs across nine families, 36 changed-bound pairs and 864 standalone
failure probes. The mixed campaign passed 69 programs including five fixed
probes. Nine tapes used raw bytes and 60 were compressed.

## Can different recordings contain the same choice?

The integer below contains two copies of a ten-byte pattern, 1,004
bytes apart. One extra high bit makes the recording body 1,025 bytes.
Save this as `Compare.hs` and run `cabal exec -- runghc -package=zizek Compare.hs`
after building the package.

```haskell
import Data.Bits (bit, shiftL)
import qualified Hegel.Runner as R

main :: IO ()
main = do
  let prefix = 0x01000100010001000100
      x = prefix + shiftL prefix (8 * 1004) + bit 8112
      saved = R.consumedBlob [R.IntNode x x x]
  print saved
```

Expect `"AXic7dOxDQAACAJBiZ3772orFUOYPxI2eJXNtl8ZgM/Sug4nCgER"`.
Earlier versions returned `"AXicY2QAAq7vzECSEQ5HwSgYBcMZwPM6IwAnCgER"`.
Both decode to the same integer. A test that compared the number alone
would miss the change in saved bytes. The [native regression](test/Spec.hs)
also repeats a pattern 4,050 bytes away.

## Unused text on replay

V1 text consists of length-prefixed 32-bit words. The decoder requires
every declared word even when an earlier draw fails. A non-scalar
record stays opaque until consumed, at which point a text draw reports
replay overrun. The [tests](test/Spec.hs) exercise surrogate endpoints,
0x110000, 0xffffffff and a missing byte.

## Cloned streams

`H.clone` creates a child of the current stream. Use `H.inChild` to
draw or create another child within the same property invocation.

```haskell
nested :: H.Property ()
nested = do
  first <- H.clone
  second <- H.clone
  y <- H.inChild second (H.forAll (G.integer 0 10))
  x <- H.inChild first (H.forAll (G.integer 0 10))
  H.assert (x + y < 4) "sum"
```

The tape stores the first child before the second. The failure notes
record `y` before `x`, in the order they were drawn. Passing a child
to a later case aborts the check. Nested replay allows unused choices
inside each child and rejects missing or incompatible consumed choices.

The portable worker supports integer and boolean steps and nesting
through 100 child levels. Shrinking covers single integer leaves,
two integer fields with a shared lower bound in the tested ranges, and
two sibling integer leaves. Other tree shapes can generate and replay,
but have no general reducer. Exact behavior outside the exercised
schedules, ranges and compression sizes remains open.

From `properties/` with the built worker in `w`, run

```bash
families=()
for f in $(python -c 'import json; print(*sorted({x["family"] for x in json.load(open("reports/matrix.json"))["inputs"] if x["family"].startswith("clone-")}))'); do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --vary-budget --seed 1452554 --cases 24 \
  --out /tmp/haskell-clones.json --worker "$w"
python recheck.py /tmp/haskell-clones.json --replay-only --check-fixed --exact-blob --worker "$w"
python clone_prefix.py --worker haskell "$w" --out /tmp/haskell-prefix.json
python clone_replay.py /tmp/haskell-clones.json --worker "$w"
```

The 26 families matched all 624 varied-budget programs. All 414 failures
replayed with exact blobs and rejected the changed predicates. The
shortened-stream checks matched 42 of 42 cases. All 2,863 replay edits
matched, including 140 rescheduled draws, 220 widened ranges, 220
excluded values and 2,283 missing or mistyped choices.

### Long child tapes and coordinated integer moves

At `ecc85de`, 144 of 454 child-limit and compression cases matched.
The writer switched to system zlib above 147 bytes. It also chose a
different match in a 143-byte tape with two child values, 2^480 and
2^480 + 1. The [native block writer](src/Hegel/ShortDeflate.hs) now
uses bounded hash chains and lazy matching through 8,192 bytes, including
the 258-byte match code. The [signed-list regression](test/Spec.hs) checks
the complete recording when the code length alphabet hits its seven-bit
limit. Exact bytes for longer tapes remain unverified.

The same revision missed six of 256 signed pair windows. For example,
seed 4692518261526596897, budget 33, two draws in −30…30 and failure on
a sum of 1 or 2 reached `[-2, 3]` after `[-2, 4]`. The next oracle move
was `[-1, 2]`. Clearing the change flags after each field led the worker
to try `[0, 3]` instead. The reducer now retains changes until both
coordinates participate. The native suite checks this sequence and
exact 143-, 148- and 290-byte input encodings.

Run from `properties/` with Bash and the same worker. The matrix matched
all 710 inputs after these changes. Combining those inputs with the 624
fresh cases matched all 1,334 programs, 1,043 exact failure replays and
1,043 changed predicates.

```bash
blocks=(reports/{child-limits,branch-blocks-before,branch-blocks,branch-probe,branch-blocks-shrink,clone-pair-window}.json)
python report_matrix.py "${blocks[@]}" --worker haskell "$w" --out /tmp/haskell-blocks.json
python recheck.py "${blocks[@]}" /tmp/haskell-clones.json --worker "$w" --replay --check-fixed --exact-blob
```

## Why does sharing the limit change the result?

A meter trips at a total of 13. Keep the seed and budget fixed and
change only how the meter divides a limit of 10 between readings.

```sh
"$(cabal list-bin exe:check)" <<'EOF'
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"fail_at":13}}
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"sized":true,"fail_at":13}}
EOF
```

Both runs draw a count of three. The first draws **7, 3, 3** and trips
the meter. With shrinking disabled, four confirmations and the final
event retain the same readings. Sharing the limit caps each reading at
`floor(10 / 3) = 3`. The second run draws **2, 1, 1** and passes.

To retain the first failure in a native test, set `H.phases = Just [H.Generate]`.

## Why keep one reading?

Suppose the meter should always read zero. Send this check to the worker.

```sh
"$(cabal list-bin exe:check)" <<'EOF'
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
"$(cabal list-bin exe:check)" <<'EOF'
{"op":"replay","program":{"kind":"counted","lo":0,"hi":8,"fail_at":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":8,"fail_at":7,"fail_through":7,"multiple_of":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
EOF
```

The count check passes because 2 is below 7. The total check fails
at exactly 7. Both return `[2, 3, 4]` and the same shorter recording.
Change `multiple_of` to 2. The odd total now fails the filter, so the
worker reports an error before checking the failure window.

`H.forAll (G.counted 8 True)` yields just the readings. Apply `sum xs`
to the resulting list of integers.
