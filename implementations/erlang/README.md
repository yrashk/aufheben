# Native Erlang scalar subset

**Native adaptation.** This frontend retains upstream code and runs on a local engine.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

This is an OTP implementation of the [ghuntley/hegel-erlang API](https://github.com/ghuntley/hegel-erlang/tree/44b4c8e109313f14733b06f2025e64f3c65a0bc9).
The header and test/hegel_tests.erl are unchanged. The public facade and
generator combinators adapt the original [MIT sources](LICENSE.hegel-erlang).
The stream, search, and tape code follow the algorithms used by Aufheben's
Elixir port. See [Hegel](LICENSE.hegel) and [SunPro](LICENSE.expm1) for
attribution. The engine needs only OTP. The separate [original binding
report](../../baselines/reports/erlang.json) uses the upstream NIF.

```erlang
Property = fun(TC) ->
    X = hegel:draw(TC, "x", hegel_gen:integer(0,255)),
    hegel:assume(X rem 2 == 0),
    X >= 17 andalso error({found,X})
end,
#{failures := [#{reason := {found,18},blob := Blob}]} =
    hegel:run(Property, #{test_cases => 128, seed => 17, print_blob => false}),
hegel:reproduce(Property, Blob).  % raises {found,18}
```

The API includes check, run, reproduce, named and silent draws, notes,
assumptions, rejection, cleanup and the header macros. Property callbacks
receive a process-local case reference. Nested runs restore the outer case.
Reproduction executes once and rethrows the property exception. Passing
or incompatible choices raise a stale reproduction error. The local
observe option records callback events. Use suppress_filter to exercise
exhaustion. Explicit seeds take precedence over HEGEL_SEED.

## Verification

Tested with OTP 28.5.0.9. Run `./test.sh` here to compile with warnings
as errors, run EUnit and check the corpus without Python or Rust.
All six upstream hegel_tests and thirteen local tests passed. The local suite
includes self-hosted threshold searches, nested checks, signed byte
boundaries through 128 bytes, incompatible tapes, health checks and cleanup.
The verifier matched 602 runs with 20,473 callbacks and 198 independent
replays. It skipped 137 unsupported runs.

From properties/ with Bash and the pinned oracle environment

```bash
w=../implementations/erlang/worker.sh
python recheck.py reports/{byte-window,elixir-scalars,clojure-scalars,clojure-int32,ocaml-scalars,ocaml-scalars-before,ocaml-shrink,ocaml-shifted-divisible,ocaml-shifted-divisible-second}.json --worker "$w"
python recheck.py reports/erlang-scalars.json --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
python differential.py --family integer-byte-window --family integer-tag-window --family boolean --family probability-mantissa --family probability-neighbors --family probability-half --family integer --family integer-tails --family integer-landmarks --family unsigned64 --family bigint --family shifted-divisible --family mapped-window --family exhausted --family sparse --cases 96 --vary-budget --seed 13013512911302019937 --out /tmp/erlang-scalars.json --worker ../implementations/erlang/worker.sh
# Deliberate corruption, expect nonzero exit
python differential.py --control --family integer --cases 16 --seed 372099174 --out /tmp/erlneg.json --worker "$w"
```

All 6,992 historical programs and one reduction matched. The independent
15-family campaign matched 1,440 fresh programs. Mixed replay checked 21
raw and 43 compressed tapes with prefix and malformed controls. The
forced-flag control detected nine mismatches and reduced the first to 0…5.

## Scope

The portable run adapter covers boolean, weighted boolean, integer and
affine generators, constants, samples and flat scalar tuples. Exact shrinking
covers a single integer, fixed pairs and selected variable lists. Other failures receive confirmation and
final replay. Map, bind, frequency and filter combinators can
generate values but lack general reduction and portable mutation coverage.
This engine follows the pinned oracle search, including the behavior in
[F80](https://yrashk.com/aufheben/findings.html#F80).
Upstream float, binary, text, event, target, database, multiple failures,
Antithesis reporting and full settings and printer compatibility remain
open. Location is accepted for macro compatibility and has no effect.

### Dependent integer draws

Two draws select the bounds of a third. After ten successful cases,
the engine samples pairs of integer choices. It checks the selected
intervals before choosing which value to copy. If copying an endpoint
collapses the final interval, the last draw must respect its new bounds.
Explicit replay rejects incompatible values. See the
[compact-interval checks](../../properties/README.md#compact-dependent-intervals)
and [F141](https://yrashk.com/aufheben/findings.html#F141).
This coverage concerns generation. General shrinking of dependent
failures remains open.

### Mixed scalar tuples

The [mixed tuple campaign](../../properties/README.md#erlang-mixed-tuples)
checks mutation across constants, booleans, integers, samples and mapped
integers. The local `hegel_gen:sampled_from/1` extension draws a zero-based
index, then returns the corresponding element. The original `sample/2`
continues to run a generator repeatedly. The worker encodes native tuples
as JSON arrays. Mutation of groups containing multiple choices remains open.

## Bounded sequence coverage

The [bounded list checks](../../properties/README.md#bounded-lists-and-replay-on-the-beam) cover integer elements, booleans
and samples. Fixed sizes consume no length choice. Variable sizes record
continuation choices, including forced decisions at both limits.
The worker can independently replay a list sum failure and report a
passing callback when the threshold increases.

## Fixed integer pairs

For a list of exactly two integers in the same range from zero to an
inclusive upper bound, the reducer tries both individual and coordinated
changes. The [fixed pair campaign](../../properties/README.md#fixed-pair-reduction-on-the-beam)
compares every probe, including truncated candidates and moves that
preserve the failure but are ineligible for acceptance. Tests cover
sum thresholds. Other predicates and arbitrary multi-choice failures
still need separate checks.

## Variable-length integer lists

For a single list with integer bounds 0 to H, the reducer can remove
entries, lower repeated values together and redistribute a sum between
elements. The [variable-length campaign](../../properties/README.md#variable-list-reduction-on-the-beam)
covers list minima of zero, one and two, including thresholds that need
four nonzero elements. It compares interrupted callbacks as well as
accepted candidates, final choices, failure blobs and independent replays.
Larger required minima, nested collections and other predicates remain
unverified.
