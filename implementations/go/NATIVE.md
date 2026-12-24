# Go implementation notes


**Native adaptation.** This frontend retains code from [hegeldev/hegel at `d5c3c738`](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/go) and uses a native engine.

The module retains its import path. Native state replaces the foreign TestCase handle, and the testing.T wrapper runs locally with CGO disabled.

**Source evidence.** `collections.go`, `composite.go` and the composite, filter, maps and oneof test files are identical. Compare the combinators and labels separately. See the [license](LICENSE) and [engine notice](LICENSE.hegel).

**Native entry point.** [`runner.go`](runner.go) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/a00a4ab751823fa5fe36439317622696db816e87).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/go.json).

**Scope.** CLI, FFI-specific and other upstream tests are outside the verified subset.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py go --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

## Short replay blocks

The native encoder follows [miniz_oxide 0.8.9](LICENSE.miniz) for
single-block replay bodies up to 8,192 bytes. Header codes use at most seven bits.
Longer tapes fall back to zlib and may differ in compressed bytes.

## Counted draws

[DrawCounted](counted.go) is an Aufheben extension. It records the length
and each element as separate draws. The [public runner](runner.go) and
[portable worker](program.go) share the reducer. Probes re-enter the
callback with a limited prefix and, for continuation probes, a fresh
stream. The worker additionally records which probes were accepted.

## Cloned streams

[Clone](clones.go) is a local extension. Each child takes four words from
its parent and inherits its distribution parameters. [Case state](case.go)
keeps children in their original choice slots. The portable observer
reports direct draws in callback order with the pinned frontend's span
labels. The [blob codec](blob.go) writes nested records recursively. Replay
checks each consumed child against its own tape. A callback may leave
unused choices in any child. Shrink trials require exact consumption.

## Shrinking nested integers

The [scalar branch reducer](clone_scalar.go) uses the existing
[integer passes](shrink.go) inside a chain of children. It retries the
original callback for each new candidate. Removing a branch can interrupt
the callback before an integer is drawn. These attempts retain the partial
choice tree and bypass the cache of completed scalar probes. The public
runner and the portable observer use the same scheduling code.

## Sibling reduction

The [sibling reducer](clone_siblings.go) applies the scalar passes to one
child at a time. Each trial invokes the original callback with both child
records. The cache key contains both integers in creation order, so a
candidate seen with a different sibling still runs. An incomplete tape
can interrupt the callback before either draw or after one draw. The
[public tests](clones_test.go) exercise both schedules and a changed
predicate against the same pinned blob.

## Nested pair reduction

The [pair passes](clone_pair.go) reuse the scalar scheduler. They test
duplicates, deletion of one or both choices, reordering, redistribution
and coordinated changes. The [runner](runner.go) re-enters the property
with actual nested records. Interrupted draws keep the consumed prefix
and completed attempts are cached. Magnitudes use arbitrary-precision
origins with bounded signed distances for the search.

The list reducer follows the stable pass priorities in libhegel 0.53.8
(`libhegel/src/native/shrinker/scheduling.rs`). After each sweep, passes
that removed choices run first, followed by those that improved values,
then idle passes. Equal priorities retain the last sweep's order. Moving
value between two elements has a separate priority from lowering both.
This covers the retained integer-list cases. It does not implement every
upstream pass or its stochastic retry policy.

The [recursive generator](recursive.go) honors recorded retry decisions
even when explicit replay supplies no random stream. A forced finish
still stops the draw. The [worker](wire.go) treats a complete tree like
a complete tuple for the unconditional failure probe and checks that
the original choices match the consumed prefix.

The local [host field reader](ipv6.go) consumes 64-bit words and wider
IPv6 offsets from the supplied tape. The runner checks every consumed
field against the original before accepting a failure. The comparison
worker also exposes unconditional IP address and UUID replays.

## Boolean copy proposals

[The portable runner](program.go) groups fair and weighted Boolean spans
under the same generator label, including inside tuple labels. This
matches the public Go API, where `Booleans()` calls
`WeightedBooleans(0.5)`. Donors still need matching choice constraints.

For seed 1465061 and budget 24, put a forced false and a forced true
before three fair Booleans. Previously callback 11 returned three true
values at the end. The [regression](labels_test.go) checks the expected
suffix of false, true and false. The first ten draws alone do not
exercise this distinction.

## Dependent integer bounds

The worker now uses the native `BigIntegers` sampler for endpoints that
do not share a signed or unsigned 64-bit representation. It compares the
two draws with `Cmp` before drawing a third number between them. Run
`go test -run TestTranslatedDependent` to compare the same 257 positions
starting at 2²⁰⁰, 2⁵⁰⁰ and 2¹¹⁵³.

### Replay a total

[The worker](wire.go) uses the same `DrawCounted` call for both
predicates. [The verdict function](program.go) adds the consumed
readings in `draws[1:]` with `big.Int`. Run
`go test -run TestReplayCountedSum` to check admission, rejection and
a raised threshold on one recording.
The [`counted-sum` example](MAINTENANCE.md#which-readings-enter-the-total)
shows how to change the predicate on a saved packet.

### Generate packet totals

[The runner](program.go) now confirms a counted total with the same
four unreported calls as a child stream without shrinking. It verifies
the replayed tape and verdict on every callback. Run
`go test -run TestGenerateCountedSum` to check the saved packet.

For `shrink: false`, use a nonnegative `fail_at`, `lo = 0`,
`hi` from 1 through 10 and a budget from 1 through 24. Optional
`multiple_of` filters totals before testing the inclusive failure window.

With `shrink: true` and `fail_at = 0`, the empty packet always fails. After five confirmations, the counted reducer
checks each complete proposal against the sum and reports interrupted
proposals before filtering. The maximum count may reach 65 for budgets
above one. A single random case supports maxima through 10.

### Keep one unit

[The counted reducer](counted.go) also supports
`fail_at = 1` when `hi` is 1 through 10, no filter excludes one and
the first failing packet starts with a positive reading. When that
reading exceeds one, the reducer tries it twice as a count without
drawing a suffix, unless it equals the initial count. It then accepts
`[1,1]` and sweeps twice, skipping cached singletons. A leading one
needs only one sweep. Other positive minima remain unsupported.

The public runner adds `ErrPropertyFailed` and `ErrDidNotReproduce`.
These expose the existing distinction to callers using `errors.Is` without
changing returned messages or the replay decision.

## Wide affine products

Go uses math/big for the affine product and offset in worker generation, shrinking and replay. The raw affine input is still int64. Forced Boolean draws now claim replay positions even outside collections. See [maintenance](MAINTENANCE.md#wide-affine-products).

### Binary32 overflow

Round the scaled interval before adding the floor. Restore the signed
endpoint on equality before narrowing. The tape retains the binary64
choice. See the [paired replay evidence](../../properties/README.md#rechecking-the-endpoint-repair)
and [native regression](MAINTENANCE.md).

The [scalar float replay comparison](../../properties/README.md#replaying-generated-winners) uses this path's native
draw and tape reader. It covers ordered windows, cancellation, signed
zeros and unordered NaNs. Only the oracle produced the search winners.

The [float tuple replay checks](../../properties/README.md#float-tuple-replay-repairs) exercise numeric and Boolean
leaves, including reached and skipped NaNs. The comparator decodes the callback word and compares it with an exact integer using math/big.

[Scalar and singleton replay](../../properties/README.md#scalar-and-singleton-repairs) checks endpoint precision
and numeric windows at finite maxima. Scalar and tuple replay use the same exact integer comparison. The engine checks binary32 bounds before taking an exclusive step.
