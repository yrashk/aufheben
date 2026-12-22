# Native Rust scalar and bounded-vector subset

**From scratch.** This frontend independently implements part of an existing API.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

The local `hegeltest` package exports `hegel`. It implements the random
stream, generation, callback runner and failure tapes in Rust without
hegeltest-c or libhegel. The [original frontend](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/rust)
is a separate baseline. Two tests in [distributions.rs](tests/distributions.rs)
adapt its distribution checks, omitting database and health settings.
See [upstream MIT notice](LICENSE.hegel).

```rust
use hegel::{TestCase, generators as gs};

#[hegel::test]
fn ordered(tc: TestCase) {
    let x = tc.draw(gs::integers::<i64>());
    let y = tc.draw(gs::integers::<i64>().min_value(x));
    assert!(x <= y);
}
```

Use `Hegel::new(body).settings(Settings::new().seed(Some(37)).test_cases(100)).run()`
to pin a stream. Supports Booleans, weighted Booleans, signed and unsigned
integers through 64 bits, map, draw, draw_silent and assume. The
[tests](tests/native.rs) show the local `failure_blob()` extension and
`reproduce_failure` on a panicking property. Replay needs unwinding enabled.
The worker accepts tuples of supported scalars and affine maps. Replay
without a threshold models an unconditional failure for the tape campaigns.

For explicit replay, the local `TestCase::replay_integer` extension
uses Dashu integers to read older signed and unsigned fixed widths and
arbitrary-width tag 10 fields. The worker uses this for plain integer
fields. For generation, use the local inclusive `gs::big_integers(lo, hi)`
with `hegel::IBig` bounds. The sampler uses machine arithmetic where
possible and samples arbitrary-width magnitudes beyond signed 128 bits.

Scalar shrinking translates one-sided intervals toward zero while keeping
their sign. Every replay restores the full offset. Both translated endpoints
must fit in magnitude in a u64. Outside that range the runner propagates the
original panic without shrinking. Affine maps and bounded vectors retain
their machine integer bounds. See the [wide checks](../../properties/README.md#filtered-wide-integers).

A failure drawing one integer enters five confirmation calls, then
the reducer replays the property with candidate choices and propagates
the final panic payload. The reducer uses signed distance from the simplest
permitted integer, remembers attempted choices and distinguishes probes
from improvements. `TestCase::phase()` and `eligible()` are local extensions.
Rejection uses the early filter check and exhaustion limit.
`Settings::suppress_filter(true)` disables the early check.

Use `gs::vecs(elements).min_size(n).max_size(n)` for fixed-length vectors.
The [pair reducer](src/shrink/pair.rs) supports two integer choices with
equal bounds starting at zero. The tested predicates fail on a positive
sum threshold. Generation duplicates compatible integer spans after ten
valid cases. See [fixed-pair commands](../../properties/README.md#fixed-pair-sum).

Use `gs::vecs(elements).min_size(a).max_size(b)` with an explicit maximum
for bounded vectors. The [vector reducer](src/shrink/list.rs) handles
one integer vector with minimum size zero, one or two, element bounds 0…hi and a sum
threshold. Tested cases include minima requiring up to four elements. It replays interrupted cuts, ranks deletion and duplicate
passes by their success and probes longer vectors on fresh child streams.
The [tests](tests/native.rs) check 32 minima and exact replay, incompatible
forced flags and stream advancement when all mutations are duplicates.
See [F71](https://yrashk.com/aufheben/findings.html#F71)
for the coordinated reductions. Interacting vectors remain outside the tested scope.
See the [vector campaigns](../../properties/README.md#duplicate-vector-mutations).

Other multi-choice and Boolean failures may propagate immediately. General mutation,
multiple failure identities, database, complete health checks, observability,
macro options, unbounded integers, floats, unbounded collections and the remaining
frontend API are open. The verifier checks complete scalar and integer vector traces and
separately replays every supported failure.

## Reproduce

Tested with rustc 1.100.1. From this directory with Cargo's default target path
and the [oracle environment](../../properties/README.md) for live comparisons, run

```bash
cargo test --locked
cargo run --locked --bin check -- ../../fixtures
cd ../../properties
worker=../implementations/rust/target/debug/check
python -S mixed_campaign.py --offline reports/mixed-integer-tapes.json --worker "$worker"
families=(--family boolean --family weighted --family probability-edges --family probability-neighbors --family probability-mantissa --family probability-half --family integer --family wide --family unsigned64 --family integer-edges --family integer-tails --family integer-landmarks --family integer-upper-seam)
python recheck.py reports/{cpp-booleans,cpp-integers,integer-edges-before,integer-edges,integer-landmarks,integer-tails-before,integer-tails,unsigned64}.json "${families[@]}" --worker "$worker"
python differential.py "${families[@]}" --cases 96 --vary-budget --seed 1783592179339704412 --out /tmp/rust-scalars.json --worker "$worker"
python recheck.py reports/{rust-shrink,rust-filter,shifted-window}.json --worker "$worker"
python recheck.py reports/{crossing-window-before,crossing-window,descending-map,divisible-before,java-mapped-window,negative-window-before,negative-window,offset-threshold-before,offset-threshold,sparse-threshold,unsigned-threshold-before,unsigned-threshold}.json --family threshold --family even --family window --family divisible --family divisible-window --family sparse-threshold --family unsigned-threshold --family offset-threshold --family negative-window --family crossing-window --family mapped --family mapped-even --family descending-map --family mapped-window --worker "$worker"
python differential.py --family threshold --family even --family window --family divisible --family divisible-window --family sparse-threshold --family unsigned-threshold --family offset-threshold --family negative-window --family crossing-window --family mapped --family mapped-even --family descending-map --family mapped-window --cases 64 --vary-budget --seed 12919426278302856115 --out /tmp/rust-shrink.json --worker "$worker"
python differential.py --family exhausted --family sparse --cases 64 --vary-budget --seed 17439581272199791128 --out /tmp/rust-filter.json --worker "$worker"
# Negative control expects a nonzero exit and reduced discrepancies.
python differential.py --control --family integer --cases 16 --vary-budget --seed 4628297716282153373 --out /tmp/rust-control.json --worker "$worker"
```

For the tail regression see [F57](https://yrashk.com/aufheben/findings.html#F57).

## Dependent integer draws

The worker draws two endpoints, then draws within their inclusive range.
The [sampling campaign](../../properties/README.md#dependent-sampling-cutoff)
matched 472 generated cases and one reduction, including changes to the
interval during mutation. General dependent shrinking remains open.
The frozen verifier completed 586 runs, 19,992 callbacks and 198 replays,
with 153 runs skipped.
