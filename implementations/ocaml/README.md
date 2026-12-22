# Native OCaml scalar and bounded-list subset

**From scratch.** This frontend independently implements part of an existing API.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

This implementation of [Hegel's OCaml API](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/ocaml)
runs in OCaml. The engine owns its stream, generation, rejection loop and
failure tape codec. Zarith uses GMP for integers and Camlzip uses zlib.
Yojson is used by the verifier. The original [OCaml baseline](../../baselines/README.md)
runs separately with its original libhegel dependency.

```ocaml
open Hegel
open Generators

let () =
  run_hegel_test ~settings:(Settings.create ~seed:7 ~test_cases:50 ()) (fun tc ->
    let n = draw tc (integers ~min_value:0 ~max_value:255 ()) in
    assume tc (n > 0);
    assert (n <= 255))
```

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
separate distinct exception origins. Unbounded and unique lists,
PPX, databases and stateful tests are unsupported.
Labels and source locations are accepted but ignored. The original
binding's [list shrink discrepancy](https://yrashk.com/aufheben/findings.html#F06)
is explained by how it groups primitive elements.

## Verification

Tested on 64-bit Linux with OCaml 5.3.0, Dune 3.25.0, Zarith 1.14,
base64 3.5.2, Camlzip 1.14 and Yojson 3.0.0. Six tests in [native.ml](native.ml)
come from the pinned frontend's primitive suite, with a local exception
helper. See [MIT notice](LICENSE.hegel). The positive tail calculation
retains the [SunPro notice](LICENSE.expm1).

```bash
opam install dune zarith base64 camlzip yojson sexplib0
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
separately. All 134 replayed failures also have complete histories. The self-hosted test captures and replays 256 integer/Boolean pairs,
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

The tested variable-length shrink scope is one list with minimum zero, one or two,
integer bounds 0…hi and a sum threshold. [Coordinated reductions](../../properties/README.md#multi-element-sums)
cover minima requiring up to four elements. Longer minima,
multiple interacting lists, nested draws and other predicates remain
unverified. The native tests exercise both paths at callback 10 and
check minima and blob replay for 32 seeds. The verifier covers 523 runs,
18,096 callbacks and 198 replays. It skips 216 other programs.
See the [differential runs](../../properties/README.md#list-element-spans).

## Dependent integer draws

The worker draws two endpoints, then draws within their inclusive range.
The [sampling campaign](../../properties/README.md#dependent-sampling-cutoff)
matched 472 generated cases and one reduction, including changes to the
interval during mutation. General dependent shrinking remains open.
The frozen verifier completed 586 runs, 19,992 callbacks and 198 replays,
with 153 runs skipped.

## Mixed tuples

Sampling, constants and mapped integers participate in the same mutation
schedule as booleans and integers. The [mixed tuple campaign](../../properties/README.md#ocaml-mixed-tuples)
covers both this frontend and the [adapted generators](adapted/README.md).
The expanded verifier matched 602 runs, 20,473 callbacks and 198 replays,
with 137 skips.

## Bounded sequence coverage

The worker now checks boolean and sampled sequences through the
native list generator. A sampled element records its zero-based index.
See the [six-worker checks](../../properties/README.md#bounded-lists-and-replay-on-the-beam). General nested sequences remain open.
