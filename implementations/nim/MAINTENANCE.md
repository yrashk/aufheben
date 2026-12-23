# Maintenance

**From scratch.** This package introduces a new API.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

Tested with 64-bit Nim 2.2.4 on Linux. Uses the standard library, system math functions, the MIT-licensed pure Nim [bigints 1.1.0](https://github.com/nim-lang/bigints/tree/3b5a106b88ec1baa904a059a1430c8335d885075) package and zlib 1.2.9 or later (headers and `-lz`) for replay. The package needs no Hegel installation. The verifier reads the shared corpus from this checkout.

Install dependencies from this directory with `nimble install --depsOnly`. Run with `nimble test` or directly with

```sh
nim c -r --path:src -o:build/check tests/check.nim
nim c --path:src -o:build/worker worker.nim
```

The worker accepts the [portable JSON-lines protocol](../../properties/README.md). Its scope covers 739 runs, 25,261 calls and 198 actual failure replays. The verifier includes both floating-point widths, comparing every raw binary64 choice and returned bit string. Portable shrinking covers the tested scalar, affine and nonnegative list-sum predicates. Raw and compressed tapes support booleans, arbitrarily large signed integers, floats, UTF-8 text and binary data. The typed API currently offers integer, boolean, float, text and byte generators, mapping, sampling and shrinking checks. The broader [conformance gaps](../../CONFORMANCE.md) remain open.

Distribution algorithms and wire behavior derive from Hegel and the other Aufheben ports. See [the upstream license](LICENSE.hegel) and [source inventory](../PORTS.md).

Binary recursive trees matched all 300 programs from the [tree campaign](../../properties/reports/trees.json). The [string campaign](../../properties/reports/nim-strings.json) identified one Unicode discrepancy in 240 programs, fixed by correcting bounded index sampling. All 240 and [400 new Unicode inputs](../../properties/reports/unicode-index.json) then matched.

## Shrinking a typed callback

`check` records the first failure and reduces its underlying draws before
raising `PropertyFailure`. Use `shrink = false` to preserve the first
input and avoid additional callback calls. Each accepted replacement
must produce the proposed choices under strict replay and still fail.
A final confirmation detects an unstable failure. Exceptions from
mapping functions and properties propagate to the caller.

The [typed reducer](src/hegel/callback_reduction.nim) recurses into
clone tapes. It bisects integer and float choices, tries false for
unforced flags and shortens text and bytes in chunks before simplifying
individual elements. With `flatMap` and `repeated`, reducing a count can
drop obsolete suffix choices. It also tries removing a contiguous block
after a candidate count to preserve subsequent independent draws. If the
old suffix is incompatible, the generator can rebuild later draws from
their simplest legal values. Each accepted tape supplies new constraints
for subsequent proposals. The reducer refuses to increase the total
number of choices. It does not reproduce the full upstream search schedule
or guarantee the smallest failure for a nonmonotone predicate.

With Nim 2.2.4 and bigints 1.1.0, run these from this directory.

```sh
mkdir -p build
nim c -r --path:src -o:build/check tests/check.nim
nim c -r --path:src -o:build/squares examples/squares.nim
nim c -r --path:src -o:build/postage examples/postage.nim
sed 's/>= 0/> 0/' examples/squares.nim >build/badsquares.nim
sed 's/(grams + 99) div 100/min(2, (grams + 99) div 100)/' examples/postage.nim >build/badpostage.nim
sed 's/cases = 64/cases = 64, shrink = false/' build/badpostage.nim >build/rawpostage.nim
for name in badsquares badpostage rawpostage; do
  nim c --path:src -o:build/$name build/$name.nim
  if build/$name; then exit 1; fi
done
```

Both originals passed. The strict square property failed on zero.
At seed 17, zero-based case 2 failed on 445 grams and reduced to 201.
The failing callback reproduced both values from their own saved blobs.
The suite covers signed and unsigned integers, arbitrary precision,
forced flags, floats, constrained characters, Unicode strings, bytes,
mapped draws, nested clones and changed predicates. It also checks that
the application can opt out of shrinking.

The two-line `readings` exercise in the manual uses seed 275 and one
case. The raw choices were `[3,7,3,3]` and the reduced choices were
`[1,0]`. Both reproduced under the same callback. The tests additionally
check a following marker, a cloned sequence, changed reading bounds and
dependent text whose width must be regenerated after lowering a count.
The printed sequence omits its length draw.

## Independent checks

From `properties/` with the pinned oracle environment active and the worker built, run

```sh
worker=../implementations/nim/build/worker
python -S conformance.py --worker "$worker"
python audit.py --out /tmp/nim-audit.json --worker "$worker"
python differential.py --replay-all reports/nim-39.json --worker "$worker"
python differential.py --cases 32 --vary-budget --out /tmp/fresh.json --worker "$worker"
python differential.py --control --family threshold --cases 10 --vary-budget --seed 4628297716282153373 --out /tmp/control.json --worker "$worker"
```

The [historical audit](../../properties/reports/nim-audit.json) passed 3,224 inputs and 12 reduced witnesses. The [fresh campaign](../../properties/reports/nim-39.json) matched 1,248 inputs across 39 families. The control deliberately changes a forced flag in eligible traces. Expect eight detected differences for that seed.

## Public replay

`check` records the first failing draw in `PropertyFailure.blob`.
`reproduce` checks that each consumed choice matches the tape
and the predicate still returns false. It raises `PropertyFailure` on
success and `ValueError` for mismatches. Generator and predicate exceptions
can also propagate.

```nim
import aufheben

let limit = initBigInt(1) shl 511
let g = pairs(bigIntegers(-limit, limit), binary(1, 8))
proc property(x: (BigInt, seq[byte])): bool = x[1].len == 0
try:
  g.check(property, seed=37, cases=1)
except PropertyFailure as failure:
  g.reproduce(property, failure.blob)
```

From properties after the build, use

```sh
worker=../implementations/nim/build/worker
for report in campaign unbounded repeated seams combined; do
  python -S mixed_campaign.py --offline "reports/mixed-$report.json" --worker "$worker"
done
for report in constraints overlap float-split; do
  python -S replay_constraints.py --offline "reports/replay-$report.json" --worker "$worker"
done
python recheck.py reports/nim-bigint.json --worker "$worker"
```

Only the last command needs the reference wheel. The native tests
include 900 generated range checks through 2,048-bit boundaries, both
Rust mixed replay examples, exceptional float bits and malformed tapes.
The signed 64-bit threshold and list reducers still need extensions for
arbitrary-precision failures.

The [fixed pair checks](../../properties/README.md#fixed-pair-worker-rechecks)
cover two equally bounded integers in 0…hi with a positive sum threshold,
including interrupted attempts, redistribution and prefix replay.

### Repeated choices in required lists

A list with three required integers can produce three consecutive
interrupted probes with choices `[true, 0, true, 2, true]`. Each one
requests a third integer after exhausting its tape. The native tests
check both reduced thresholds and replay the final failure.

To run the [larger minimum campaign](../../properties/README.md#required-list-elements-and-repeated-choices)
from `properties/` with the pinned oracle environment, use

```sh
worker=../implementations/nim/build/worker
python list_minima.py --worker "$worker" --out /tmp/minfresh187.json --seed 1451873 --cases 64
python recheck.py reports/list-minima-before.json /tmp/minfresh187.json --worker "$worker" --replay --check-fixed
```

The previous worker differed on 25 choice histories and 17 acceptance
flags. After the fix all 88 generated programs and two reductions
matched, including 90 independent replays and 90 changed thresholds.
These examples require three to five elements and allow one nonzero
integer to reach the threshold.

### Repeated transfers between list elements

With seed 4347296510 and budget 9, draw five to seven integers from 0 to
2 and fail at a sum of 4. Three transfers leave `[0,0,1,1,2]`. The next
sweep combines the ones into `[0,0,0,2,2]` on callback 93. Nim previously
tried lowering both ones first. It reached the same final list with
a different trace.

In the nested reducer, Nim 2.2.4 compiled `let start = best` as a borrow
of the sequence storage. Accepted transfers could update both sides of
the comparison. The reducer now compares the improvement count before
and after each sweep. The native regression checks the four consecutive
acceptances, the 164-call trace length and the final replay.

From `properties/` after building the worker, run

```sh
python recheck.py reports/list-minima-multiple.json --worker ../implementations/nim/build/worker --replay --check-fixed
```

All 36 programs matched, including 34 independent failure replays and
34 changed thresholds. These cases require at least two nonzero values.

### Pass order after deletion

For seed 1451900 and budget 3, draw three to five integers from 0
through 3 and fail if the sum reaches 9. After accepting `[3,3,3]`,
the oracle tries `[3,0,3]`. The old worker tried `[1,1,1]` first.
Both produced 198 callbacks and the same final result. The native
regression checks the next six probes in order and replays the blob.

From `properties/` with the pinned oracle and a current Go worker, run

```bash
worker=../implementations/nim/build/worker
python list_minima.py --multiple --cases 40 --seed 1451903 --out /tmp/after190.json --worker /tmp/go190
python recheck.py reports/{list-multiple-high-before,list-minima-before,ruby-list-minima-before,list-minima-multiple}.json /tmp/after190.json --replay --check-fixed --worker "$worker"
python recheck.py reports/{pair-limit,pair-cache,fixed-pair-wide}.json --replay --check-fixed --worker "$worker"
python list_minima.py --extra --seed 1451910 --cases 64 --worker /tmp/go190 --out /tmp/extra191.json
python recheck.py /tmp/extra191.json --replay --check-fixed --worker "$worker"
```

All 196 generated lists and four reductions matched, including 188
independent replays and 188 changed thresholds.
All 96 pair cases and 19 witnesses matched, with 33 replays and
33 changed predicates. All 64 extra cases matched, including 11
replays and 11 changed predicates. These require a sum beyond the
maximum possible with only the mandatory elements.

### Passing callbacks on replay

When a changed list threshold lets a saved failure pass, the JSON worker
returns the passing callback with its choices and the consumed tape.
Missing thresholds, rejected callbacks and invalid list tapes still
produce errors. This diagnostic behavior leaves the public reproduction
API unchanged.

```bash
python recheck.py reports/{list-multiple-high-before,list-minima-extra,list-extra-boundary}.json --worker ../implementations/nim/build/worker --replay-only --check-fixed
```

From `properties/`, this check matched 55 failing callbacks and 55 passing
callbacks after raising the thresholds. It skipped 59 nonfailures.

### Counted draws

The portable worker supports a zero-based count followed by that many
integers, optionally narrowing the element range with the count.
It checks divisibility after consuming all draws. The native tests
cover prefix extension, repair after a copied count, malformed replay
and self-hosted range and verdict properties. The worker also
[shrinks empty-sequence failures](../../properties/README.md#shrinking-counted-draws-to-zero).
Tests cover [one- and two-element minima](../../properties/README.md#shrinking-counted-draws-to-two)
and [minima through ten](../../properties/README.md#upper-counted-minima)
with count limits up to ten. To check the historical mutations from
`properties/`, build the workers and run

```bash
python recheck.py reports/lean-{counted-before,counted,sized}.json \
  --worker 'julia --project=../implementations/julia ../implementations/julia/worker.jl' \
  --worker ../implementations/nim/build/worker
```

See the [filtered campaign](../../properties/README.md#filtered-counted-draws)
for the rejection and health check comparisons.

Short replay bodies up to 8,192 bytes use a native single-block encoder
following miniz_oxide 0.8.9 ([license](LICENSE.miniz)). When the Huffman
table describing the block needs a code longer than seven bits, the
encoder redistributes code lengths. The regression test checks the
exact recording of a 31-item list reduced from [seed 713414](https://yrashk.com/aufheben/findings.html#F258)
and decodes it back to the original signed values. Bodies above 8,192 bytes
use zlib, which may produce different strings for the same choices.
See [F126](https://yrashk.com/aufheben/findings.html#F126).

The matcher searches groups of three candidates and checks for a
longer match at the next byte through length 127. The native regression
uses 291 zero bytes in a 300-byte tape body, exercising the length-258
symbol with no extra bits. The Nim worker matched all 321 traces and
failure blobs in the two reports, including the reduced witness.
To repeat from `properties/` after building, run

```bash
python report_matrix.py reports/branch-blocks-before.json reports/branch-blocks.json \
  --out /tmp/nim-blocks.json --worker nim ../implementations/nim/build/worker
```

### Cloned streams

`cloned(g)` draws from a new child stream with its own replay tape.
For example, `cloned(pairs(integers(1,10),booleans()))` keeps the two
choices together in a single child. Wrapping it again creates a grandchild.
Sibling replay consumes children in creation order even if reads are interleaved.

The [worker campaigns](../../properties/README.md#nim-clone-streams)
cover chains with one or two integer leaves and two siblings with one
integer each. Search distances are limited to one eighth of the maximum
machine integer to leave room for rank and sum arithmetic. Absolute
choices can be larger. The public `check` API still reports the first failure.

### Binary tree replay

The worker matched all 96 [varied tree programs](../../properties/reports/tree-varied.json)
in the independent replay check. It compares one generated draw, replays
a failure in both raw and compressed envelopes, and rejects a missing
ordinary finish marker. After two completed retries the next marker is
forced false, including on a short tape. The reference also replays the
blob that Nim returns.
From `properties/`, run

```sh
python tree_replay.py reports/tree-varied.json --worker ../implementations/nim/build/worker
```

The [native regression](tests/check.nim) uses seed 15998078693349660331,
depth 2 and a limit of 11 leaves. A retry discards the first leaf, −2,
before producing `[3, 0]`. These probes use an always-failing property
with shrinking disabled. General tree shrinking remains open.

## IP address and UUID replay

The worker handles unconditional failures after a single IPv4, IPv6
or UUID draw. The [native tests](tests/check.nim) check a 121-bit IPv6
offset, the mixed IPv4 path, surplus fields after the nil UUID flag
and invalid prefixes. General address shrinking remains unverified.

From `properties/` with the pinned oracle and compiled worker, run

```bash
python address_replay.py reports/{lean-addresses,ipv4-prefixes}.json \
  --worker nim ../implementations/nim/build/worker --out /tmp/nim-address-replay.json
```

All 289 cases matched for generation and replay with the original,
raw and compressed tapes. Removing the final field prevented replay.

### Text after the last draw

A V1 tape can end with unused text containing a surrogate or a value
above U+10FFFF. The decoder preserves these 32-bit words as an opaque
field. Consuming the field as a string fails. A truncated field makes
the whole tape invalid, even when unused. The native tests cover both
cases and verify a lossless round trip of the unused bytes.

## Which readings enter the total?

A packet holds `[2, 1, 33, 66]`. The first number requests two readings.
The meter therefore reports **1 + 33 = 34**. The spare 66 stays unread.
Run this after building the worker to move the alarm threshold by one.

```sh
for floor in 34 35; do
  printf '{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":66,"sized":true,"multiple_of":17,"fail_at":%s},"blob":"AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw=="}\n' "$floor" |
    build/worker | grep -o '"verdict":"[a-z]*"'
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
    build/worker | grep -o '"draws":\[[0-9,]*\]\|"status":"[a-z]*"' | awk '!seen[$0]++'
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
  build/worker | grep -o '"draws":\[[0-9,]*\]' | sed -n '1p;$p'
```

The first draw is `[3,7,3,3]`. The last is `[0]`, the count alone.
Its total is zero.

## Which reading keeps the alarm on?

Raise the threshold to one. This time the empty packet passes.
Look for the first shorter packet that still fails.

```sh
printf '%s\n' '{"seed":38,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":1,"shrink":true}}' |
  build/worker | sed 's/^.*"trace":\[//' | grep -o '"draws":\[[0-9,]*\]' | awk '!seen[$0]++' | head -4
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
