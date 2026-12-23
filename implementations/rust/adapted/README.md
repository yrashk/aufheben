# Rust frontend adaptation

## Keep the bounds together

Use `flat_map` to select a second generator after drawing the lower bound. The
inner `map` keeps both endpoints in the result.

[Verification](#verification)

```rust
use hegel::{TestCase, generators as gs, generators::Generator};

#[hegel::test]
fn interval(tc: TestCase) {
    let pair = gs::integers::<i16>().flat_map(|lo| {
        gs::integers::<i16>().min_value(lo).map(move |hi| (lo, hi))
    });
    let (lo, hi) = tc.draw(pair);
    assert!(lo <= hi);
}
```

### What to expect

The pair is ordered but can have zero width. A strict comparison fails when
the two endpoints coincide.

---

**Native adaptation.** This crate retains selected modules and numeric tests
from [hegeldev/hegel at `d5c3c738`](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/rust)
under the [MIT license](LICENSE). The [independent Rust frontend](../README.md)
and this one share the local engine. Cargo's `engine` dependency resolves to
the parent directory's `hegeltest` package. Neither frontend loads libhegel,
calls the reference core or consults fixtures during generation.

## What was adapted

The [generators](src/generators/mod.rs) retain upstream's primitive integer
trait and builders, Booleans, constants, sampling, map, flat-map and bounded
vector builders. Signed and unsigned types through 128 bits keep the compact
i64 and sign-extended 17-byte paths. The [case](src/test_case.rs) decodes
those bounds locally. The native `big_integers` extension also handles wider
intervals. For a third draw bounded by two earlier choices, the borrowed
case exposes `dependent_big_integer` from the local engine. The
[wide interval example](../README.md#dependent-integer-draws) works
with both frontends. Vector elements are drawn through the adapted
generator trait.

The [runner](src/runner.rs) keeps the builder interface and borrows each
case from the local engine, which handles settings, random streams,
reductions, failure tapes and the test macro. The [shared verifier](../src/bin/check.rs)
is compiled against this crate as `check-adapted`. With no argument it reads
JSON lines from standard input. Passing a fixture directory selects corpus
verification.

Only one reproduction is supported per runner and replay requires panic
unwinding. Bounds errors panic. Vectors require an explicit maximum.
The original label hashes remain informational. Explicit spans drive mutation.
The borrowed case exposes [collection and binary tree methods](../README.md#structural-collections-and-binary-trees)
from the shared Rust engine. Silent draws have the same behavior as draws.
General multi-choice shrinking, float and text shrinking, database
support, full health checks, state machines and observation reporting remain open.

## Verification

From this directory with Cargo's default target path and the
[oracle environment](../../../properties/README.md) for differential checks, run

```bash
cargo test --locked
cargo run --locked --bin check-adapted -- ../../../fixtures
cd ../../../properties
worker=../implementations/rust/adapted/target/debug/check-adapted
python differential.py --family list --family sum --family dependent-pool \
  --family signed-endpoints --family weighted --family probability-half \
  --family exhausted --family sparse --family mapped-window --family integer-tails \
  --family unsigned64 --family bigint --family replay-block-width \
  --cases 48 --vary-budget --seed 71308534779 --out /tmp/rust-adapted.json --worker "$worker"
python recheck.py /tmp/rust-adapted.json reports/dependent-compact-before.json \
  reports/elixir-scalars.json --replay --check-fixed --worker "$worker"
```

On rustc 1.100.1, the 12 upstream integer tests with [local helpers](tests/upstream.rs),
five [native tests](tests/native.rs), seven [shared collection tests](../tests/collections.rs)
and one doctest passed. The verifier matched 679 runs,
23,402 callbacks and 198 additional replays. It skipped 60 runs. All 624 fresh
programs matched. Including those programs and historical reports, rechecking
matched 1,992 generated cases and one reduction, with 391 independent failure
replays and 391 changed predicates. These results cover the listed inputs only.

The adapted vector builder and borrowed test case also passed the
[required list checks](../README.md#required-integer-vector-elements).
For each of the 139 inputs the worker matched the trace, replayed the
failure blob independently and passed after the sum threshold increased.

The adapted worker also runs the [list ordering and replay checks](../README.md#list-ordering-and-replay).
It exposes the final event and consumed tape when a list threshold
changes. The public reproduction API still requires a failing callback.

### Counted sequences

The borrowed case exposes the [native counted draw](../README.md#counted-sequences)
through its existing dereference to the shared engine. The adaptation's
own runner invokes the callback for generation, shrinking and reproduction.
The method is an Aufheben extension. Try the [three-reading example](../README.md#how-much-can-the-third-reading-use)
with `cargo run --locked --bin check-adapted` in this directory. At a
shared limit of 84 the last reading fits exactly. At 83 it falls outside
the allowed interval.

The borrowed test case exposes the same local [address and UUID
extensions](../README.md#addresses-and-uuids) through dereferencing.

The borrowed case also exposes [byte and Unicode draws](../README.md#byte-strings-and-unicode)
through the shared engine. Base64 supports the worker's JSON encoding.

## Public float generators

The [adapted builder](src/generators/numeric.rs) supports `f32` and
`f64`, inclusive and exclusive bounds, and separate controls for NaN,
infinity and subnormal values. For example, this generates the smallest
positive binary32 value.

```rust
use hegel::{Hegel, generators as gs};

Hegel::new(|tc| {
    let g = gs::floats::<f32>()
        .min_value_exclusive(0.0)
        .max_value_exclusive(f32::from_bits(2));
    assert_eq!(tc.draw(g), f32::from_bits(1));
}).run();
```

The [retained float tests](tests/numbers/test_floats.rs) exercise the
public builder with bounds drawn during each test. The [local tests](tests/native.rs)
also inspect the effective bounds, reject empty domains and change the
predicate after replay. On rustc 1.100.1 the adaptation passed 24 upstream
float tests, 12 upstream integer tests, 24 other tests and three doctests.

The portable worker calls [the shared engine](../README.md#floating-point-draws)
directly with `tc.float(width, lo, hi)`. That path returns a widened
value and retains binary64 NaN payloads. The typed builder returns an
actual `f32` or `f64`. A typed `f32` cannot retain every binary64 NaN
payload. The original choice stays on the tape. General float shrinking
and upstream printing support remain open.

### Open floating-point endpoints

In a float program, `lo_open` and `hi_open` exclude their respective
bounds. Both default to false. The worker steps inward at the requested
width before deriving the minimum nonzero magnitude. This example
leaves a single value, the smallest positive binary32 subnormal.

```json
{"seed":1,"budget":1,"program":{"kind":"float","width":32,"lo":-0.0,"lo_open":true,"hi":2.802596928649634e-45,"hi_open":true}}
```
