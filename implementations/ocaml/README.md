# Native OCaml property testing

## Discard zero before checking a bound

Draw a byte-sized integer and require a positive value. Zero is discarded
before it can reach the assertion.

[Verification](#verification)

```ocaml
open Hegel
open Generators

let () =
  run_hegel_test ~settings:(Settings.create ~seed:7 ~test_cases:50 ()) (fun tc ->
    let n = draw tc (integers ~min_value:0 ~max_value:255 ()) in
    assume tc (n > 0);
    assert (n <= 255))
```

### What to expect

The upper endpoint is inclusive. Change `<= 255` to `< 255` and a draw of 255
becomes a failure.

---

**From scratch.** This frontend independently implements part of an existing API.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

This implementation of [Hegel's OCaml API](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/ocaml)
runs in OCaml. The engine owns its stream, generation, rejection loop and
failure tape codec. Zarith uses GMP for integers and Camlzip uses zlib.
Yojson is used by the verifier. The original [OCaml baseline](../../baselines/README.md)
runs separately with its original libhegel dependency.

The [interface](hegel.mli) also exposes local extensions for choice nodes,
failure blobs, unsigned seed bits and Zarith integers. Plain integer generation
uses the signed 128-bit sampler when both endpoints fit. Outside that
interval the sampler chooses a magnitude by bit length and draws offset
bytes with rejection. Tests cover positive and negative ranges, one-bit
offsets and values beyond 1,024 bits. See the [reduced cases](../../properties/reports/ocaml-offset-before.json). The JSON worker composes tuples and affine
transforms over those primitives. It checks rejection limits and supports
one explicit failure tape. Failures with one integer choice or a supported
integer list enter five confirmation calls, then
shrink by rerunning the callback and propagating the final exception.
Other failures still propagate immediately. The runner does not yet
separate distinct exception origins. Unbounded lists,
PPX, databases and stateful tests are unsupported.
Draw labels and source locations are accepted but ignored. Use `span` to group choices. The original
binding's [list shrink discrepancy](https://yrashk.com/aufheben/findings.html#F06)
is explained by how it groups primitive elements.

## Verification

Tested on 64-bit Linux with OCaml 5.3.0, Dune 3.25.0, Zarith 1.14,
base64 3.5.2, Camlzip 1.14, ipaddr 5.6.2 and Yojson 3.0.0. Eleven tests in [native.ml](native.ml)
come from the pinned frontend's primitive suite, with a local exception
helper. See [MIT notice](LICENSE.hegel). The positive tail calculation
retains the [SunPro notice](LICENSE.expm1).

```bash
opam install dune zarith base64 camlzip yojson sexplib0 ipaddr
dune build
dune runtest
_build/default/check.exe ../../fixtures
cd ../../properties
w=../implementations/ocaml/_build/default/check.exe
python -S decoder_campaign.py --offline reports/v1-decoder.json --worker "$w"
python -S integer_decoder.py --offline reports/integer-decoder.json --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
families=(--family boolean --family weighted --family probability-edges --family probability-neighbors --family probability-mantissa --family probability-half --family integer --family wide --family unsigned64 --family integer-edges --family integer-tails --family integer-landmarks --family integer-upper-seam --family exhausted --family sparse)
python recheck.py reports/{cpp-booleans,cpp-integers,integer-edges-before,integer-edges,integer-landmarks,integer-tails-before,integer-tails,unsigned64,rust-filter,ocaml-scalars-before,ocaml-scalars}.json "${families[@]}" --worker "$w"
python differential.py "${families[@]}" --cases 96 --vary-budget --seed 10979140514881675547 --out /tmp/ocaml-scalars.json --worker "$w"
python differential.py --family integer-int63 --cases 128 --vary-budget --seed 1966140055698702883 --out /tmp/int63.json --worker "$w"
# Expected nonzero exit from the deliberately perturbed comparison
python differential.py --control --family integer --cases 16 --vary-budget --seed 550417798 --out /tmp/ocaml-control.json --worker "$w"
```

The standalone verifier counts complete histories and final failure replays
separately. All 198 replayed failures also have complete histories. The self-hosted test captures and replays 256 integer/Boolean pairs,
checks both values and choice metadata, and rejects incompatible tapes.

### Scalar shrinking

```bash
# From properties/
sf=(--family threshold --family even --family window --family divisible --family divisible-window --family sparse-threshold --family unsigned-threshold --family offset-threshold --family negative-window --family crossing-window --family mapped --family mapped-even --family descending-map --family mapped-window --family shifted-window)
python recheck.py reports/{ocaml-shrink,rust-shrink,shifted-window,crossing-window-before,crossing-window,descending-map,divisible-before,java-mapped-window,negative-window-before,negative-window,offset-threshold-before,offset-threshold,sparse-threshold,unsigned-threshold-before,unsigned-threshold}.json "${sf[@]}" --worker "$w"
python differential.py "${sf[@]}" --cases 80 --vary-budget --seed 35641362895133481 --out /tmp/ocaml-shrink.json --worker "$w"
python recheck.py reports/{shifted-divisible,ocaml-shifted-divisible-second}.json --worker "$w"
```

The [native tests](native.ml) check five confirmations, exact attempts,
an unstable predicate, rejection during shrinking and replay of the minimum.

### Fixed integer pairs

`Generators.lists (integers ~min_value:0 ~max_value:11 ()) ~min_size:2 ~max_size:2 ()`
draws two choices with no continuation bits. The runner mutates a passing
pair by copying an element over its sibling. It tracks previously seen
pairs and consumes the selection words even when skipping a cached result.
The shrinker coordinates equal values, common offsets and redistribution.
A short tape during a shrink attempt interrupts the callback. Explicit
replay still permits a failing callback to consume a prefix.

Generation and explicit replay support fixed nonunique lengths. Mutation
and coordinated shrinking cover pairs of integers with the same 0-based
bounds. The tests check a mutation at callback 11 and minima for 32 seeds.
The fixed-pair programs live in separate differential reports.

```bash
# From properties/
python recheck.py reports/fixed-pair*.json --worker "$w"
python pair_replay.py reports/fixed-pair-wide.json --worker "$w"
python differential.py --family fixed-pair-sum --family fixed-pair-bytes --cases 128 --vary-budget --seed 11836408641853531 --out /tmp/ocaml-pairs.json --worker "$w"
python differential.py --family fixed-pair-sum --cases 96 --vary-budget --seed 9644678180999588014 --out /tmp/ocaml-pairs-small.json --worker "$w"
```

### Variable-length lists

`lists (integers ~min_value:0 ~max_value:9 ()) ~max_size:6 ()` records
a continuation flag before each element and a stop flag. The flags are
forced below the minimum and at the maximum. Mutation copies individual
integers. The public API follows the original primitive draw convention.
The local option `~group_elements:true` selects the additional span used
in portable traces. The worker defaults to that convention. See
[F06](https://yrashk.com/aufheben/findings.html#F06).

The reducer handles a single list with integer bounds 0…hi and a sum
threshold. [Coordinated reductions](../../properties/README.md#multi-element-sums)
cover thresholds requiring up to four nonzero elements. For minimum lengths
three through five, the [additional checks](../../properties/README.md#checking-the-saved-list-regressions)
use thresholds reachable with one nonzero element. A [second campaign](../../properties/README.md#sums-requiring-several-nonzero-elements)
requires two to five nonzero values. Larger required lengths,
multiple interacting lists, nested draws and other predicates need further tests. The native tests exercise both paths at callback 10 and
check minima and blob replay for 32 seeds.
See the [differential runs](../../properties/README.md#list-element-spans).

## Dependent integer draws

The worker draws two endpoints, then draws within their inclusive range.
The [sampling campaign](../../properties/README.md#dependent-sampling-cutoff)
matched 472 generated cases and one reduction, including changes to the
interval during mutation. General dependent shrinking remains open.

## Mixed tuples

Sampling, constants and mapped integers participate in the same mutation
schedule as booleans and integers. The [mixed tuple campaign](../../properties/README.md#ocaml-mixed-tuples)
covers both this frontend and the [adapted generators](adapted/README.md).

## Bounded sequence coverage

The worker now checks boolean and sampled sequences through the
native list generator. A sampled element records its zero-based index.
See the [six-worker checks](../../properties/README.md#bounded-lists-and-replay-on-the-beam).

## Structural collections and retry limits

The worker composes nested tuples, branches and sequences. Repeated
generator shapes share a span label. Mutation can copy whole subtrees
of choices, including the contents of a variable-length sequence.
Explicit replay validates every type, bound and forced continuation.
Only generated prefixes may repair stale choices or draw a fresh suffix.

```ocaml
open Hegel
open Generators

let () =
  let g = lists (integers ~min_value:0 ~max_value:3 ())
      ~min_size:2 ~max_size:5 ~unique:true () in
  run_hegel_test ~settings:(Settings.create ~test_cases:64 ~seed:17 ()) (fun tc ->
    let xs = draw tc g in
    assert (List.length xs = List.length (List.sort_uniq compare xs)))
```

Distinct draws use OCaml structural equality. Repeated attempts remain in
the tape. Integer sets are sorted only when producing their JSON values.
`filtered tc keep draw` tries up to three times. Exhaustion interrupts
generation before the property receives a value. `select_map` removes
positions as they are chosen and calls the supplied function on each
index. This lets subsequences retain repeated values and dictionaries
draw each Boolean before picking another key. The dictionary worker
requires distinct string keys. General nested shrinking remains open.

Both frozen verifiers matched 739 runs, 25,261 callbacks and 198 failure
replays with no skipped runs. The [native tests](native.ml)
include the F158 mutation regression, filter exhaustion, position sampling
and a distinct list replayed with a changed predicate.

From `properties/` with both executables built and the pinned oracle installed,
repeat the 640-case smoke check in Bash.

```bash
w=../implementations/ocaml/_build/default/check.exe
a=../implementations/ocaml/_build/default/adapted/check.exe
python differential.py --family records --family nested --family nested-limits --family nested-alias-paths --family branch --family alias-branches --family mixed-records --family unique --family unique-precision --family unique-pressure --family set --family filter --family filter-boundaries --family flatmap --family permutation --family subsequence --family repeated-populations --family dict --family dict-capacity --family discard --cases 32 --vary-budget --seed 7351841 --out /tmp/ocaml184.json --worker "$w"
python recheck.py /tmp/ocaml184.json --worker "$w" --worker "$a"
```

### Required list regressions

Both OCaml workers matched 136 generated cases, three reductions and
139 independent replays with changed thresholds. To recheck, build both
workers and generate the 64 additional inputs as in the
[required list campaign](../../properties/README.md#required-list-elements-and-repeated-choices).
From `properties/` run

```bash
o=../implementations/ocaml/_build/default
python recheck.py reports/{list-minima-before,ruby-list-minima-before}.json /tmp/minfresh187.json --replay --check-fixed --worker "$o/check.exe" --worker "$o/adapted/check.exe"
```

### List pass order and replay

All [114 saved histories](../../properties/README.md#strict-list-replay-after-a-threshold-change)
matched, including the probe after deleting an item at seed 1451900.
All 55 failure tapes reproduced and showed a passing callback when the
threshold increased. The seven focused checks also exercise unused
choices, malformed tapes, changed bounds and a missing predicate.

### Binary trees

```ocaml
let leaf = Generators.integers ~min_value:1 ~max_value:1 ()
let size = Generators.binary_tree ~max_depth:4 ~max_leaves:8 ~leaf ~branch:(+)
let () = run_hegel_test (fun tc ->
  let n = draw tc size in
  assert (1 <= n && n <= 8))
```

The branch function combines two child values in left-to-right draw order.
The worker uses the same generator with a pair constructor to preserve
the tree. A single root span contains all retry attempts. The tests in
[native.ml](native.ml) cover a discarded complete leaf, a discarded
branch and a mutation that changes the final tree. This API covers
binary branches. Arbitrary recursive combinators and general tree
shrinking remain open.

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

The local extension `Generators.counted` draws a length and that many
integers. With `~sized:true` the upper element bound is the maximum
divided by the length, rounded down. A zero length produces no elements.

```ocaml
open Hegel

let () =
  let settings = Settings.create ~seed:55 ~test_cases:32 () in
  run_hegel_test ~settings (fun tc ->
    let xs = draw tc (Generators.counted ~maximum:6 ~sized:true ()) in
    assume tc (List.length xs mod 3 = 0);
    assert (xs = []))
```

This example deliberately fails. Its reduced value is three zeros.
Use one counted draw per callback with a verdict based on the length.
Maxima through 65 are supported for generation and failures at zero.
A positive failing minimum requires a maximum of ten or less.

### Why does changing the maximum break replay?

Try the recording `AXicY2YAAi5GIMEEoRghlCIAAlUASQ==`. It holds a count
of two followed by the values 1 and 33. Replay can use a maximum above
the generation limit because the recording already supplies the count.

In the callback, `draw tc (Generators.counted ~maximum:66 ~sized:true ())`
returns `[1; 33]`. The [replay example](native.ml) catches
`Did_not_reproduce` when the last choice no longer fits.

Lower the maximum to 65 and the two elements can each use at most
`floor(65 / 2) = 32`. Replay rejects 33. It never rounds the value down.

### Can a long recording round-trip unchanged?

The [native example](native.ml) replays 1,024 readings. Both the first
and last are 65,600. Use `draw tc (Generators.counted ~maximum:65600 ~sized:false ())`
to allow each reading to reach the maximum independently.

The uncompressed recording occupies exactly 8,192 bytes. The writer
can refer back 8,171 bytes to the first reading. The test checks
every value and then compares the new recording byte for byte with
the original. Larger recordings use a fallback compressor and may
differ in their encoded bytes.

Both workers matched all 432 cases from the SBCL and Rust campaigns
in the [counted checks](../../properties/README.md#counted-draws-and-replay).
The 64 shrink histories, 975 shrunk tape checks and 1,799 unshrunk tape
checks also matched. The [native tests](native.ml) include direct
reproduction and all 74 calls at seed 16.

### IP addresses and UUIDs

`Generators.ip_addresses ()` produces an `Ipaddr.t` of either family.
Use the optional version argument to select one family. The local
`ipv4_network` extension accepts an `Ipaddr.V4.Prefix.t` and includes
both endpoints. The local `uuids` extension produces lowercase,
hyphenated strings. It supports versions 1 through 5. Only unversioned
draws can opt into the nil UUID with `~allow_nil:true`.

```ocaml
open Hegel

let () =
  let subnet = Ipaddr.V4.Prefix.of_string_exn "192.0.2.0/24" in
  run_hegel_test (fun tc ->
    let ip = draw tc (Generators.ipv4_network subnet) in
    let uuid = draw tc (Generators.uuids ~version:4 ()) in
    assert (match ip with Ipaddr.V4 v -> Ipaddr.V4.Prefix.mem v subnet | _ -> false);
    assert (uuid.[14] = '4'))
```

At seed 6260705749513799520 the eleventh IPv4 draw previously gave
`46.198.198.172` instead of `192.0.0.0`. The raw fields had been
eligible for individual integer mutation. They now record choices
without independent generator spans. Native tests cover that case,
IPv6 and UUID mutation, nil draws, prefix endpoints and a combined
IPv6 and UUID tape with a changed predicate. General address shrinking
remains unverified.

Run from `properties/` in Bash. Each worker matched 192 fresh cases.

```bash
oc=../implementations/ocaml/_build/default
opts=(--family ipv4 --family ipv4-boundaries --family ipv6 --family uuid --cases 48 --vary-budget)
python differential.py "${opts[@]}" --seed 1452037 --out /tmp/oc1452037.json --worker "$oc/check.exe"
python differential.py "${opts[@]}" --seed 1452038 --out /tmp/oc1452038.json --worker "$oc/adapted/check.exe"
```

### Byte strings and scalar text

```ocaml
open Hegel.Generators

let packet = binary ~min_size:255 ~max_size:257 ()
let token = text ~alphabet:"0Za\u{301}🙂" ~min_size:1 ~max_size:8 ()
let printable = characters ~codec:"ascii" ~min_codepoint:32 ~exclude_characters:"!" ()
```

`binary` returns mutable bytes and keeps an immutable copy in the
choice record. `text` returns UTF-8 with lengths measured in Unicode
scalars. `characters` returns one `Uchar.t` from an interval with optional
inclusions and exclusions. Supported codecs are ASCII, Latin-1 and
UTF-8. The maximum size defaults to 100 or the minimum plus 100 when
the minimum exceeds 100. The implementation limits lengths to 2²².
General byte and text shrinking remains open.

From `properties/` after rebuilding both workers, each path matched
320 fresh programs and 877 historical ones.

```bash
w=../implementations/ocaml/_build/default
families=()
for f in binary byte-lengths byte-plateau alphabet alphabet-order text string-boundaries unicode unicode-seams character-filters; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --cases 32 --seed 1452057 --vary-budget --out /tmp/oc205.json --worker "$w/check.exe"
python recheck.py reports/{unicode-index,unicode-seams,unicode,cpp-bytes}.json /tmp/oc205.json \
  --worker "$w/check.exe" --worker "$w/adapted/check.exe"
```

For standalone replay, both workers matched 320 cases from the same
saved programs. The check compares draws, choice nodes and tape payloads
across raw and compressed envelopes. For nonempty tapes it also requires
rejection after dropping the final choice. Run from `properties/` using
the paths above.

```bash
python address_replay.py reports/clojure-sized.json --worker ocaml "$w/check.exe" --worker ocaml-adapted "$w/adapted/check.exe" --out /tmp/ocaml-sized-replay.json
```

## Floating point

`draw tc (floats ~min_value:(-1.) ~max_value:1. ())` draws a binary64
value. The `~width:32` extension requires exactly representable endpoints
and returns a binary32 value widened to OCaml's `float`. The tape always
stores the original binary64 bits. A finite choice that overflows binary32
is mapped back into the finite interval using its mantissa. The native
tests check that replay validates the original sign even if this mapping
changes it. General float shrinking remains open.

On OCaml 5.3.0, both workers matched 288 fresh cases. Both
frontends matched 2,169 historical cases, 864 blob replays and 36 IEEE
patterns including the changed-bound controls. The campaigns cover
inclusive bounds. The shared native suite also checks exclusive bounds
and invalid flag combinations. From `properties/` with the pinned oracle
installed, run in Bash

```bash
oc=../implementations/ocaml/_build/default
workers=(--worker ocaml "$oc/check.exe" --worker ocaml-adapted "$oc/adapted/check.exe")
families=()
for name in float32 float64 float-adjacent float-bounds float-extremes float-fraction float-normal-seam float-subnormal float-zero; do
  families+=(--family "$name")
done
python differential.py "${families[@]}" --cases 32 --seed 1452084 --vary-budget --out /tmp/ocaml208.json --worker "$oc/check.exe"
python differential.py "${families[@]}" --cases 32 --seed 1452084 --vary-budget --out /tmp/ocaml208-adapted.json --worker "$oc/adapted/check.exe"
python report_matrix.py reports/{rust-floats,rust-adapted-floats,float-rank-before,float-zero-before,float-zero-neighbor,java-floats-before}.json --out /tmp/ocamg208.json "${workers[@]}"
python address_replay.py reports/rust-floats.json --jobs 2 --out /tmp/ocamr208.json "${workers[@]}"
python float_bounds.py --out /tmp/ocamb208.json "${workers[@]}"
```

## Cloned streams

`clone tc` creates a child that accepts the same generators as its parent.
An idle child still reserves a tape position. Drawing from the children
in reverse order does not swap the recorded values. Both frontends
provide this extension through the same native OCaml engine.

```ocaml
open Hegel

let () =
  let settings = Settings.create ~seed:14 ~test_cases:32 () in
  let gen = Generators.integers ~min_value:0 ~max_value:99 () in
  run_hegel_test ~settings (fun tc ->
    let first = clone tc in
    let second = clone tc in
    let x = draw second gen in
    let y = draw first gen in
    assert (x + y < 80))
```

This property intentionally fails. The final draws are 31 and 49. The
blob `AXicY2JgYGBlBBIMXCDSEIktDwAEzAB1` records 49 in the first
child and 31 in the second. Pass it in `~failure_blobs:[blob]` to
replay. Raising the threshold to 81 makes the failure stale.

Shrinking covers nested chains ending in one or two integers and two
siblings with one integer each. For unequal pair bounds the reducer
supports two intervals starting at zero. Other schedules can generate,
confirm and replay a counterexample without minimizing it. Use
`~shrink_clones:false` for generation-only clone programs.

From `properties/` with hegeltest 0.6.1 and libhegel 0.53.8, run in Bash

```bash
w=../implementations/ocaml/_build/default
workers=(--worker "$w/check.exe" --worker "$w/adapted/check.exe")
families=()
for name in $(python -c 'import json; print(*[k for k in json.load(open("reports/matrix.json"))["workers"]["ocaml"] if k.startswith("clone-")])'); do
  families+=(--family "$name")
done
python differential.py "${families[@]}" --seed 1452102 --cases 12 --vary-budget \
  --worker "$w/check.exe" --out /tmp/ocaml210.json
python recheck.py /tmp/ocaml210.json "${workers[@]}" --replay --check-fixed
python recheck.py /tmp/ocaml210.json "${workers[@]}" --replay-only --check-fixed
python clone_replay.py /tmp/ocaml210.json "${workers[@]}"
python recheck.py reports/*clone*.json "${workers[@]}" --reduced-only --replay --check-fixed
```

On OCaml 5.3.0 and Dune 3.25.0 both paths matched 312 varied-budget
programs across 26 families, 218 independent failures and 218 changed
predicates each. Each passed 1,508 edited replay checks, including 72
rescheduled draws and 117 widened domains. The nine historical reductions
also matched, including seven failures and their changed predicates.
These are sampled results. The two frontends share the same reducer.

### Unused text on a scalar tape

`AAIAAAAAAAAEAQAAAADYAAA=` contains a zero followed by a single
text word, 0xD800. Replaying just the integer succeeds. The returned
tape includes only the zero. A text draw at the next position rejects
the surrogate. Removing one byte from the text word invalidates even
the integer-only replay, since every declared record must be complete.
Both frontends use the same decoder and test these cases alongside
words 0x110000 and 0xFFFFFFFF.

## Why does sharing the limit change the result?

A meter trips at a total of 13. Keep the seed and budget fixed and
change only how the meter divides a limit of 10 between readings.

```sh
_build/default/check.exe <<'EOF'
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"fail_at":13}}
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"sized":true,"fail_at":13}}
EOF
```

Both runs draw a count of three. The first draws **7, 3, 3** and trips
the meter. With shrinking disabled, four confirmations and the final
event retain the same readings. Sharing the limit caps each reading at
`floor(10 / 3) = 3`. The second run draws **2, 1, 1** and passes.

To retain the first failure in a native test, pass `~shrink_counted:false` to `run_hegel_test`.

## Why keep one reading?

Suppose the meter should always read zero. Send this check to the worker.

```sh
_build/default/check.exe <<'EOF'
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
_build/default/check.exe <<'EOF'
{"op":"replay","program":{"kind":"counted","lo":0,"hi":8,"fail_at":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":8,"fail_at":7,"fail_through":7,"multiple_of":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
EOF
```

The count check passes because 2 is below 7. The total check fails
at exactly 7. Both return `[2, 3, 4]` and the same shorter recording.
Change `multiple_of` to 2. The odd total now fails the filter, so the
worker reports an error before checking the failure window.

`draw tc (Generators.counted ~maximum:8 ~sized:true ())` returns
just the readings. For this packet, `List.fold_left (+) 0 xs` gives 7.
