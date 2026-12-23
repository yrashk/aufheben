# Lean implementation notes


**Native adaptation.** This frontend retains code from [alok/hegel-lean at `541e32b5`](https://github.com/alok/hegel-lean/tree/541e32b510be1ac99050ac752e857ca4d4d4c59b) and uses a native engine.

Generator, arbitrary instances, settings and property APIs were adapted to Lean streams, shrink passes and tapes. The C adapter is for zlib only.

**Source evidence.** Replay, Diff, Report/Types and both files under Tests are unchanged. Compare `Hegel/Gen.lean` for API changes. See the [license](LICENSE) and [engine notice](LICENSE.hegel).

**Native entry point.** [`Hegel/Runner.lean`](Hegel/Runner.lean) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/5e4d06dc9097a8d36ee40ccf0a65322a32b54324).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/lean.json).

**Scope.** The upstream engine pin differs from the common oracle version.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py lean --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

## Collection mutation

The [native runner](Hegel/Runner.lean) tracks repeated generator ranges
and copies compatible spans using the order of first registration.
[Gen.lean](Hegel/Gen.lean) handles strict replay separately from stale
choices in a generated mutation. [Arbitrary.lean](Hegel/Arbitrary.lean)
implements retry limits and position selection. These algorithms follow
the [native Python engine](../python/hegel/engine.py). The portable
adapter constructs structural labels and normalizes sets and dictionaries.

## Integer lists

[Gen.array](Hegel/Arbitrary.lean) records size bounds and the end of the
draw. The runner selects [ListShrink](Hegel/ListShrink.lean) for a single
variable array or fixed pair with one nonnegative integer choice per
element and a common zero-based interval. The pass order follows the
[TypeScript reducer](../typescript/src/list-shrink.ts). Lean runs the
property on proposed tapes, including incomplete cuts, and preserves
the failure identity during deletion and coordinated integer reduction.
The reducer and its cache run entirely in Lean.

After each sweep the reducer first runs passes that removed choices, then
those that lowered values, then idle passes. Each group keeps its previous
order. Moving value between positions and lowering both positions run
independently, following the [native Python scheduler](../python/hegel/shrink.py).
Fixed pairs skip both span and block deletion because they have no
continuation flags.

## Binary trees

[Tree.lean](Hegel/Tree.lean) is a local extension exported by
[Hegel.lean](Hegel.lean). It samples the leaf target with a wide integer
product, retains partial subtree spans on budget overflow and records
forced stops at the depth and retry limits. The [worker](Main.lean)
uses the same generator as the [native tests](Tests.lean).

The local address extensions in [Gen.lean](Hegel/Gen.lean) share
integer and Boolean choice recording with the ordinary generators.
They omit separate mutation spans for internal fields. The ordered
network ranges follow Hegel special.rs under [MIT](LICENSE.hegel).
The checker formats the results for comparison.

[Hegel.Sized](Hegel/Sized.lean) implements byte vectors, ordered scalar
intervals and the weighted subset sampler. The special strings follow
Hegel under [MIT](LICENSE.hegel). The local tape codec stores bytes
and little-endian Unicode scalar values as distinct choice types.

[Hegel/Floats.lean](Hegel/Floats.lean) retains the pinned
`Gen.FloatConfig`, adjacent-value helper and empty-domain checks from
`Hegel/Gen.lean`. The generator now draws from a native Lean stream.
`Gen.floatBits` and `Gen.floatWidth` expose additional width and payload
controls. Raw binary64 choices are stored directly on the version-1 tape.

[Clones.lean](Hegel/Clones.lean) implements child stream creation, independent
tape cursors and nested observations. [CloneShrink.lean](Hegel/CloneShrink.lean)
ports the ordered passes from the project's Julia implementation using
Lean integers and local caches. Both compile into the Lean package.

## Fair and weighted Boolean spans

Both program names use `Gen.bool`. The worker now gives them a common
outer label, including inside nested tuple labels. Copy proposals select
a pair by span group first, then require equal probability constraints.
Seed 0 with budget 11 and probabilities 0.5, 0 and 0.5 exercises that
distinction. The eleventh callback draws three false values. All 384
supplemental Boolean stream and copy histories matched after the change.

## Generate by total

The [meter example](examples/README.md#why-does-sharing-the-limit-change-the-result)
uses `counted-sum` with explicit `shrink: false`, `lo: 0`, a maximum
from 1 through 10 and a budget from 1 through 24. Supply `fail_at` and
optionally `fail_through` for an inclusive window. The `multiple_of`
filter checks the sum before applying that window. The first failure
gets four unreported confirmations and a final observation with the
original choices.

With `shrink: true` and `fail_at: 0`, the worker accepts maxima from
0 through 65. The [empty packet](examples/README.md#when-does-an-empty-packet-fail)
remains a failure. Five confirmations precede shrinking. Each complete
attempt checks the sum again. Incomplete packets report an interruption.

For [one positive reading](MAINTENANCE.md#why-keep-one-reading), use
`fail_at: 1`, no filter and a maximum from 1 through 10. The first
failing packet must start with a positive reading. If it exceeds 1,
the search lowers it to 1 and tries longer packets in two rounds.
Removing the count also produces two interrupted probes unless the
first reading equals the original count. Each complete packet rechecks
`fail_through`. A leading zero and higher failure thresholds remain
unsupported for positive-sum shrinking.

## Replay by total

The [total example](MAINTENANCE.md#does-the-count-belong-in-the-total) uses
`counted-sum` to replay a saved packet. The count still controls the number of
readings and any shared bound. Filters and inclusive failure thresholds
use the sum of the consumed readings. The [native checks](Tests.lean)
exercise replay with a sum predicate.
