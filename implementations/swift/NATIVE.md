# Swift implementation notes

## Swift nassersala

**Native adaptation.** This frontend retains code from [nassersala/hegel-swift at `4aa279f8`](https://github.com/nassersala/hegel-swift/tree/4aa279f81b67a4905a75ab9f6ebad1b86577b302) and uses a native engine.

Selected generator code and API declarations use a shared Swift engine under `Sources/Aufheben/`. Each package supplies its own Hegel module.

[Collections.swift](nassersala/Sources/Hegel/Collections.swift) adapts the pinned
`Primitives.swift` and `TestCase.swift`. The array factory still draws through
the element recipe. A native list records continuation flags and replaces
the upstream collection handle. `element` and `oneOf` use native index draws.

The [wide integer generator](nassersala/Sources/Hegel/Gen.swift) adds an Aufheben-specific Int128 entry point. Signed 64-bit intervals continue through `Gen<Int64>.int(in:)`.

[Collections.swift](semantical/Sources/Hegel/Collections.swift) adapts the pinned
`CollectionGenerators.swift` and `GeneratorFactories.swift`. The array,
set and permutation recipes use Swift draws and a per-draw uniqueness
predicate. Explicit sizes use this package's range endpoint helpers.
Unbounded collections use `Int.max` as the representable upper limit.
The upstream handle and its FFI lifecycle are absent.

**Source evidence.** Selected original test bodies are in `Tests/HegelTests/Original.swift`. The runner and settings were adapted. See the [license](nassersala/LICENSE) and [engine notice](LICENSE.hegel).

**Native entry point.** [`nassersala/Sources/Hegel/Runner.swift`](nassersala/Sources/Hegel/Runner.swift) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/19c15d79732b38254d2871b254da139ed42c570f).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/nassersala.json).

**Scope.** The two packages have distinct API and test coverage. Select one module per client.

## Swift Semantical

**Native adaptation.** This frontend retains code from [Semantical/hegel-swift at `5ae3a97b`](https://github.com/Semantical/hegel-swift/tree/5ae3a97bbaa1829662be08beed6f4b5761a20b3f) and uses a native engine.

Selected generator code and API declarations use a shared Swift engine under `Sources/Aufheben/`. Each package supplies its own Hegel module.

[Collections.swift](semantical/Sources/Hegel/Collections.swift) adapts the pinned
`CollectionGenerators.swift` and `GeneratorFactories.swift`. The array,
set and permutation recipes use Swift draws and a per-draw uniqueness
predicate. Explicit sizes use this package's range endpoint helpers.
Unbounded collections use `Int.max` as the representable upper limit.
The upstream handle and its FFI lifecycle are absent.

**Source evidence.** Selected original test bodies are in `Tests/HegelTests/Original.swift`. Gen, Generator and HegelError are byte-identical upstream files. See the [license](semantical/LICENSE) and [engine notice](LICENSE.hegel).

**Native entry point.** [`semantical/Sources/Hegel/Property.swift`](semantical/Sources/Hegel/Property.swift) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/19c15d79732b38254d2871b254da139ed42c570f).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/semantical.json).

**Scope.** The two packages have distinct API and test coverage. Select one module per client.

## Shared collection behavior

[Engine.swift](Sources/Aufheben/Engine.swift) implements the native draws,
filter retries and prefix validation. [Stream.swift](Sources/Aufheben/Stream.swift)
groups spans by generator structure, following the pinned reference's
`try_span_mutation`. [Harness.swift](Sources/Conformance/Harness.swift)
constructs the portable programs and calls each package's primitive
generators. Its dictionary and nested branch support does not establish
that every upstream factory is implemented in either package.

[IntegerList.swift](Sources/Aufheben/IntegerList.swift) adds a Swift
reducer shared by both packages. It follows the search order explored
in the [TypeScript list reducer](../typescript/src/list-shrink.ts) and
[Go shrinker](../go/shrink.go). Neither is a build or runtime dependency.
The runner recognizes one array of uniformly bounded nonnegative integers
from the actual draws. It runs the property again on candidate tapes,
including partial prefixes that interrupt required elements, and preserves
the five confirmation calls. Fixed pairs use two integer choices without
continuation markers and skip span and block deletion. The scheduler
orders passes by progress after each sweep. Deletions take priority
over changes to values, followed by idle passes. Each group preserves
the previous order. Moving part of one integer to another has its own
priority, independent of reducing both values together. Arbitrary nested
array reductions remain open.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py swift --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

### Recursive binary generation

The [Nassersala function](nassersala/Sources/Hegel/Collections.swift)
and [Semantical factory](semantical/Sources/Hegel/Collections.swift)
are local extensions. Both invoke the [native Swift engine](Sources/Aufheben/Engine.swift)
for the leaf budget, span boundaries and retry choices. Each draws
leaves through its own frontend. The shared checker converts the
result to JSON after generation, without adding a mapping span.

### Integer bounds beyond Int128

[Nassersala](nassersala/Sources/Hegel/WideInteger.swift) and
[Semantical](semantical/Sources/Hegel/WideInteger.swift) each add
`Gen<WideInteger>.wideInteger(in:)` as a local extension. Both use
the shared [Swift integer representation](Sources/Aufheben/WideInteger.swift).
The [stream](Sources/Aufheben/Stream.swift) samples offsets around
the nearest value to zero. The [runner](Sources/Aufheben/Engine.swift)
translates narrow one-sided intervals before reduction and restores
the exact value before each property call. The [codec](Sources/Aufheben/Tape.swift)
uses minimal signed little-endian bytes. These additions leave both
upstream fixed-width generator APIs intact.

### IP addresses and UUIDs

[Nassersala](nassersala/Sources/Hegel/Addresses.swift) and
[Semantical](semantical/Sources/Hegel/Addresses.swift) each expose local
`Gen` factories. Both call the [Swift implementation](Sources/Aufheben/Addresses.swift).
The special network order follows the pinned core's `special.rs`
([MIT license](LICENSE.hegel)). Component choices enter the tape without
registering individually copyable spans. The checker invokes the public
factories and converts the typed results to portable strings.

The [address replay check](../../properties/address_replay.py) uses
an unconditional failure after one IP address or UUID draw. The worker
returns the consumed choices, including bits overwritten by UUID
versioning. It rejects a missing final field. This check does not
exercise address shrinking.

### Byte strings and text

Both [Nassersala](nassersala/Sources/Hegel/Sized.swift) and
[Semantical](semantical/Sources/Hegel/Sized.swift) wrap the shared
[Swift draws](Sources/Aufheben/Sized.swift) in local generators.
The text generator retains scalar arrays so Swift grapheme segmentation
cannot change the choice count. The [constant pool](Sources/Aufheben/StringPool.swift)
uses Hegel's ordered GLOBAL_CONSTANTS_STRINGS under the
[MIT license](LICENSE.hegel). Byte and scalar lengths share a bounded
geometric distribution.

Standalone replay decodes bytes directly and text as little-endian
Unicode scalar values. The engine checks lengths and alphabet membership
before exposing a recorded value to the property.

### Floating-point draws

Both adaptations add `Gen<Double>.floatingPoint(width:in:)` in their
`Sized.swift` extensions. They use the same [Swift sampler](Sources/Aufheben/Floating.swift)
and preserve binary64 choices on tape, including the payload and sign of NaNs.
The sampling categories and binary32 projection follow the
[Aufheben Rust](../rust/src/floats.rs) and [Python](../python/hegel/floats.py)
implementations. Neither is needed at runtime. Replay checks the original
bits against the new bounds before applying the width conversion.

### Child streams

The [Nassersala TestCase](nassersala/Sources/Hegel/Runner.swift) and
[Semantical TestCase](semantical/Sources/Hegel/TestCase.swift) each add
a native `clone()` method. Both adapters use the same [Swift stream](Sources/Aufheben/Stream.swift)
and [child recorder](Sources/Aufheben/Engine.swift). They draw through
their respective public generators, including `Gen<WideInteger>.wideInteger(in:)`
for large offsets. The [observer](Sources/Conformance/Harness.swift) translates
each child’s primitive spans to the pinned Python labels.

The [cloned integer reducer](Sources/Aufheben/CloneShrink.swift) follows
the pass order of the [Nim implementation](../nim/src/hegel/clone_shrink.nim).
The [magnitude search](Sources/Aufheben/IntegerSearch.swift) is shared
with Swift’s integer list reducer. A child reserves a tape position at
creation and accumulates its own choices until the callback returns.
Completed leaf attempts can reuse a recorded outcome. Missing fields
still produce interrupted callbacks, including their empty spans.

## Boolean tuple shape

Both Swift paths use [the same program translator](Sources/Conformance/Harness.swift).
A fair flag and an explicitly weighted flag share one label in a tuple
shape. Their probabilities remain separate choice constraints. Distinct
labels prevented the mutation scheduler from recognizing repeated pairs.

[The regression](Tests/EngineTests/BooleanProducts.swift) draws two pairs
at seed 1, budget 12. The first pair starts with a fair flag and the
second with a weighted flag of probability 0.5. Their respective final
flags are forced false and true. Callback 11 must produce
`[[false,false],[false,true]]`. Each Swift path matched 480 histories,
including 96 regrouped Boolean products, using Swift 6.4.2.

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
use the sum of the consumed readings. The [native checks](Tests/EngineTests/Engine.swift)
exercise replay with a sum predicate.
