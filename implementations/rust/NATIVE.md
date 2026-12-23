# Rust implementation notes


**From scratch.** Aufheben independently implements part of the API provided by [hegeldev/hegel at `d5c3c738`](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/rust).

The independent hegeltest package exports hegel. Its procedural macro, stream, reducer and blob codec run without the reference crate.

**Source evidence.** Two distribution tests adapt upstream examples and omit database and health settings. Compare the two macro definitions to inspect the narrower signature. See the [Hegel license](LICENSE.hegel).

**Native entry point.** [`src/lib.rs`](src/lib.rs) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/909795bc317e0760981ad83abe3cd6c7ad84c885).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/rust.json).

**Scope.** The attribute macro and public generator set are partial.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py rust --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

The local `generators::big_integers` extension uses Dashu for arithmetic.
[Sampling](src/stream.rs), [scalar reduction and replay](src/lib.rs) and
the [worker](src/bin/check.rs) are local. The public extension takes two
inclusive bounds. See [native tests](tests/native.rs) for examples.

## Rust adapted

**Native adaptation.** This frontend retains code from
[hegeldev/hegel at `d5c3c738`](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/rust)
under the [MIT license](adapted/LICENSE). See the [entry point](adapted/src/lib.rs),
[tests and commands](adapted/README.md) and separate [upstream report](../../baselines/reports/rust.json).

The runner builder, generator combinators, primitive integer dispatch, Booleans,
sampling, bounded vector builders and twelve integer test bodies come from that
frontend. A borrowed test case replaces the FFI handle. The parent Rust package
supplies the native engine, test macro, settings, reduction and tape codec.
The same verifier source compiles separately against each frontend. Neither
depends on the reference core. Run `python3 implementations/provenance.py rust-adapted --diff`
from the repository root to inspect the changes.

## Dependent integers beyond machine bounds

Both [workers](src/bin/check.rs) decode the endpoints as Dashu integers.
The compact path applies when the lower and upper bounds fit the native
interval and their difference fits an unsigned 64-bit word. Otherwise
the worker uses the frontend’s own `big_integers` builder for each
endpoint and `TestCase::dependent_big_integer` for the final draw.

The [shared tests](tests/wide_dependent.rs) check that copies recompute
the third interval even after it collapses to a singleton. During
generation, an incompatible copied value becomes the closest permitted
integer to zero. Explicit replay rejects an incompatible saved value.
The third choice retains its original bounds and value at full precision.

## Shared structural generation

[collections.rs](src/collections.rs) implements mutation by repeated
generator ranges and the retry and position APIs. [tree.rs](src/tree.rs)
implements the binary case of the [recursive sampler](../python/hegel/recursion.py)
in native Rust. A completed binary branch always has two children, so
the arity estimate stays at two. Both frontends run the same
[collection tests](tests/collections.rs), including stale retries and
changed predicates on actual recorded trees. These methods are local
extensions accessible through the adapted case's existing dereference
to the Rust engine. No upstream package was changed.

Both paths share the [integer vector reducer](src/shrink/list.rs). Its
repeated-window pass follows the [local Go implementation](../go/shrink.go).
Slot parity distinguishes continuation flags from integer values. The
reducer also checks that both windows have the same forced markers before
proposing a deletion. Each distinct cut runs in descending order, even
when two cuts produce the same interrupted callback.

The stable order in [the vector reducer](src/shrink/list.rs) follows
`libhegel/src/native/shrinker/scheduling.rs` at 0.53.8 and the
[local Python reducer](../python/hegel/shrink.py). A sweep ranks each
pass by whether it shortened the tape, lowered the values, or made no
progress. Stable sorting keeps ties in the previous order. Redistributing
values and lowering multiple values together have separate priorities.
This does not implement stochastic retry budgets or arbitrary predicates.

The shared [worker](src/bin/check.rs) uses a private typed unwind to
return a completed callback and its consumed tape on list replay. The
property still evaluates its actual predicate. A missing predicate,
rejected input or incomplete tape cannot produce a passing event.
Ordinary library calls to `reproduce_failure` still signal a failure
to reproduce when a property passes.

Both frontends expose [counted sequences](src/counted.rs) on the shared
case. The reducer invokes the callback on shorter prefixes to discover
the smallest failing count. It retries passing shorter counts with fresh
suffixes, reduces repeated elements together and records partially consumed
probes. See [the supported bounds](MAINTENANCE.md#counted-sequences).
The shared worker also checks that affine replay has a failure predicate.

Both paths use [address and UUID generators](src/addresses.rs) on the
native test case. The ordered special networks follow Hegel's MIT-licensed
special.rs. Component choices remain visible in the trace without opening
individual integer spans for mutation.

[Byte and Unicode choices](src/sized.rs) use the native stream and
the ordered Hegel string constants under [MIT](LICENSE.hegel).
[The codec](src/blob.rs) handles byte records and UTF-32LE scalar records.

Both paths use the local [float sampler](src/floats.rs). It implements
the same category schedule as the independent Python engine, retaining
the original binary64 bits in the [tape codec](src/blob.rs). The adapted
case exposes this method through its existing borrow of the native case.

### Adapted float API

The [numeric module](adapted/src/generators/numeric.rs) retains the float
trait, builder, signed-zero ordering, parameter cache and validation from
the [pinned frontend](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/rust/src/generators/numeric.rs).
Argument errors use Rust panics. The local sampler adjusts exclusive
bounds at the chosen width and records the effective constraints. The
[optional generator](adapted/src/generators/combinators.rs) draws the
presence flag and inner value locally without the upstream printer.
The first 165 lines of [the upstream float tests](adapted/tests/numbers/test_floats.rs)
exercise both widths with the local [test helpers](adapted/tests/upstream.rs).

The two Rust paths share nested choice tapes and the reducer in
`src/shrink/clones.rs`. The public `Clone` implementation creates a
new child stream. On the adapted path the borrowed root and owned
child are represented with `Cow`. The test in `tests/child.rs` runs
against both public APIs.

### Replay a total

The [shared worker](src/bin/check.rs) calls each frontend’s
`draw_counted` and sums the returned packet after index zero in
`IBig`. Both worker test suites include
`counted_sum_excludes_count_and_trailing_choice`.
The [`counted-sum` example](MAINTENANCE.md#which-readings-enter-the-total)
shows how to change the predicate on a saved packet.

### Generate packet totals

Both frontends use
[`Settings::shrink_counted(false)`](src/lib.rs) to confirm the original
packet four times and report it once. The worker test
`counted_sum_confirms_the_first_packet` checks the unreported phases
and the explicit final observation.

For `shrink: false`, use a nonnegative `fail_at`, `lo = 0`,
`hi` from 1 through 10 and a budget from 1 through 24. Optional
`multiple_of` filters totals before testing the inclusive failure window.

With `shrink: true` and `fail_at = 0`, the empty packet always fails. After five confirmations, the counted reducer
checks each complete proposal against the sum and reports interrupted
proposals before filtering. The maximum count may reach 65 for budgets
above one. A single random case supports maxima through 10.

### Keep one unit

[The counted reducer](src/counted.rs) also supports
`fail_at = 1` when `hi` is 1 through 10, no filter excludes one and
the first failing packet starts with a positive reading. When that
reading exceeds one, the reducer tries it twice as a count without
drawing a suffix, unless it equals the initial count. It then accepts
`[1,1]` and sweeps twice, skipping cached singletons. A leading one
needs only one sweep. Other positive minima remain unsupported.
