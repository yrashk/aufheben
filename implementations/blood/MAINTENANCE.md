# Maintenance

## Running the test

This test checks that the square of every even integer in the sample
is divisible by four. Put it in a `.blood` file in the `hegel` package.
The [runnable example](examples/example.blood) lives in the examples directory.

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

## Frozen corpus

From this directory run `./worker --verify`. The native verifier compares complete events and results for supported programs. It matched all 739 histories, comprising 25,261 callbacks, and independently verified 198 failure tapes and final events. All 64 previously replay-only list histories matched through generation and shrinking. No histories were skipped.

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

## Shrink a variable-length list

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

Blood 0.0.19 matched all 205 historical inputs and 24 fresh programs with
inclusive failure windows. From `properties/` run the following checks.

```bash
w=../implementations/blood/worker
python differential.py --family fixed-pair-window --vary-budget --cases 24 --seed 1452705 --out /tmp/blood-window270.json --worker "$w"
python report_matrix.py reports/{pair-order,pair-order-seams,pair-order-fresh,pair-cache,pair-limit}.json /tmp/blood-window270.json --worker blood "$w" --out /tmp/blood-fixed-pairs.json
```

## Generate and shrink counted sequences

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

## Independent child streams

Blood 0.0.19 matched 432 fresh programs across nine stream families.
The combined replay check reproduced 1,096 exact failures, passed 1,096
changed predicates and skipped 382 nonfailures. Run from `properties/`
after building the worker.

All 204 fresh programs across 17 paired and sibling families matched the
pinned oracle. Adding 96 wide reduction cases to the replay check yielded
237 byte-exact failures, 237 successful predicate changes and 63 skipped
nonfailures. To regenerate the sample from `properties/`, use the same
worker as above.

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

```bash
pairs=()
for f in $(python -c 'import json; print(*(b["family"] for b in json.load(open("reports/erlang-pairs.json"))["batches"]))'); do
  pairs+=(--family "$f")
done
python differential.py "${pairs[@]}" --vary-budget --seed 1452611 --cases 12 --out /tmp/blood-pairs261.json --worker "$w"
python recheck.py /tmp/blood-pairs261.json reports/branch-blocks-shrink.json --replay-only --check-fixed --exact-blob --worker "$w"
```

## Generate and replay binary trees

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

Run the following checks from `properties/` to exercise endpoint parsing,
open bounds, replay with changed bounds and binary32 rounding ties.

```sh
w=../implementations/blood/worker
python report_matrix.py reports/float-open-{closed,lower,upper,both}.json reports/float-endpoints.json \
  --out /tmp/blood-float-endpoints.json --worker blood "$w"
python float_bounds.py --worker blood "$w" --out /tmp/blood-float-bounds.json
python float_rounding.py --worker blood "$w" --out /tmp/blood-float-rounding.json
```

## Changing an integer formula during replay

The worker reports a nonreproducing replay when the scalar filter
rejects the mapped value. A completed, passing callback still returns
its event and the recording of the choices it consumed.

From properties, run projection_replay.py with this worker and
`--subset rejected` to compare an accepted multiple with the same
choice mapped one unit higher. Both manual exercises and their
documented mutations were checked alongside the worker.
