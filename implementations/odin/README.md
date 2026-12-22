# Native Odin scalar subset

**Native adaptation.** This frontend retains upstream code and runs on a local engine.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

Import `hegel` from this directory. The stream, property runner, scalar
shrinker and tape codec run in Odin. The only system library calls for
sampling and compression are to libm and zlib. The original
[Odin baseline](../../baselines/reports/odin.json) retains its own Rust
engine. See [F12](https://yrashk.com/aufheben/findings.html#F12)
for the different outcome when filtering rejects every input.

```odin
package example

import "core:testing"
import "../hegel"

@(test)
bounded :: proc(t: ^testing.T) {
    hegel.test(t, proc(tc: ^hegel.Test_Case) {
        n := hegel.draw(tc, hegel.integers(u64, 1, 100), "n")
        hegel.expect(tc, n <= 100)
    }, {seed = 42, test_cases = 32})
}
```

Use `run` or `run_with_data` for a result you can inspect. Set
`Settings.reproduce` to a failure's blob to replay it before calling
`destroy_run_result` on the original. The observer receives a borrowed
node slice valid during the callback. Drawn data lives in a per-case
arena. As in the original, assertion and rejection jumps skip intervening
defers. Keep resources that require cleanup outside the property.

## Verification

Tested with Odin dev-2026-08-nightly 902106f on Linux x86-64 with clang
and zlib. From this directory run

```bash
mkdir -p build
odin test tests -out:build/tests
odin build check -out:build/check
build/check ../../fixtures/*.json ../../fixtures/oracle/*.json
```

All 36 tests passed, including 28 selected original tests and eight
local checks. The verifier compared 399 runs with 13,619 callbacks and
replayed 134 blobs. It skipped 340 unsupported runs. Without path
arguments the checker speaks the JSON-lines protocol.

With the oracle environment active, use Bash

```bash
cd ../../properties
w=../implementations/odin/build/check
families=(--family bounded-integral --family integer-byte-window --family integer-tag-window --family boolean --family probability-mantissa --family probability-neighbors --family probability-half --family integer --family integer-tails --family integer-landmarks --family unsigned64 --family shifted-divisible --family mapped-window --family exhausted --family sparse)
python recheck.py reports/{odin-scalars-before,haskell-scalars-second,haskell-scalars-before,bounded-integral-before,erlang-scalars,byte-window,elixir-scalars,clojure-scalars,clojure-int32,ocaml-scalars,ocaml-scalars-before,ocaml-shrink,ocaml-shifted-divisible,ocaml-shifted-divisible-second}.json "${families[@]}" --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
python differential.py --family signed-wide-tail "${families[@]}" --cases 96 --vary-budget --seed 3331897428291237741 --out /tmp/odin-scalars.json --worker "$w"
# Deliberate corruption, expect exit 1
python differential.py --control --family integer --cases 16 --seed 372099174 --out /tmp/odin-control.json --worker "$w"
```

The [initial campaign](../../properties/reports/odin-scalars-before.json)
at seed 8137632663215161832 exposed [F86](https://yrashk.com/aufheben/findings.html#F86).
The corrected sampler matched 10,448 historical programs and six reductions.
The [second campaign](../../properties/reports/odin-scalars.json)
matched 1,536 new programs in 16 families. Mixed generation and replay
matched 21 raw and 43 compressed tapes with prefix and malformed controls.
Deliberate forced-flag corruption produced nine differences and reduced
the first to 0…5.

## Scope

The public API includes typed integers through i128 and u128, booleans,
mapping, filtering, sampling, composite generators, assertions and
reproduction. The worker exercises signed 128-bit endpoints and a subset
of unsigned generation. It assumes affine arithmetic fits i128. It
supports mixed primitive tuples for generation and explicit replay.
Homogeneous primitive tuples now support [copy mutation](../../properties/README.md#mapped-tuple-mutation).
The `counted_integers` helper returns the count followed by its values.
Count-based reduction covers empty minima through upper bound 32 and
positive minima through ten. Dynamic DEFLATE blocks for 48–128 byte
tapes follow [miniz_oxide 0.8.9](LICENSE.miniz). Other lengths use zlib.
General multi-choice shrinking, nested span transformations, floats,
collections, arbitrary-size integers and full unsigned sampling parity
are open. Single integer shrinking groups failures by source location.
Derandomization uses seed zero. Only generation, optional shrinking,
filter health checks and explicit replay have engine support. Database
storage, profiles, statistics, verbosity, unbounded settings, targeting,
multiple failures and full original API and test parity remain open.
Tape decoding is limited to 16 MiB and 2²⁰ choices.

## Attribution

[hegel-odin 19fa871](https://github.com/deepankarsharma/hegel-odin/tree/19fa871022c614961d6f68794f0a13675f6a5086)
is distributed under [Apache-2.0](LICENSE). The generator, numeric,
runner and test case API files are adapted and marked. Tests retain
the original helper and selected original test bodies. See also
[Hegel](LICENSE.hegel) and [SunPro](LICENSE.expm1).

## Dependent integer draws

The worker draws two endpoints, then draws within their inclusive range.
The [sampling campaign](../../properties/README.md#dependent-sampling-cutoff)
matched 472 generated cases and one reduction, including changes to the
interval during mutation. General dependent shrinking remains open.
The frozen verifier completed 462 runs, 15,515 callbacks and 134 replays,
with 277 runs skipped.
