# Java implementation notes


**Native adaptation.** This frontend retains code from [hegeldev/hegel at `d5c3c738`](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/java) and uses a native engine.

The JDK runner, stream and tape replace the native provider layer. Label hashing and filter limits are local.

**Source evidence.** The shared generator classes, tuple records, reports and exceptions include unchanged files. Recursive and UUID tests include selected upstream examples. See the [Hegel license](LICENSE.hegel).

**Native entry point.** [`src/main/java/dev/hegel/Hegel.java`](src/main/java/dev/hegel/Hegel.java) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/bc6dc8757ccbd1eb61fbff1693536645dafd3a02).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/java.json).

**Scope.** The JDK API subset has separate limits from the portable adapter, including optional nil UUID generation.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py java --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

## Short replay bodies

The [native writer](src/main/java/dev/hegel/ShortDeflate.java) follows the single-block encoding of
miniz_oxide 0.8.9 ([license](LICENSE.miniz)). It uses fixed codes below
48 bytes and computes dynamic codes through 8,192 bytes. A 31-integer
regression from seed 713414 forces an eight-bit code in a header that allows
only seven. The writer redistributes code lengths to fit that limit and
checks the 15-bit limit for literals and distances. Longer bodies use the
platform compressor, where exact bytes remain unverified. See the
[patterned replay checks](../../properties/README.md#patterned-replay-bodies).

**What changed after 1,024 bytes?** With 96 readings, widening one
integer pushed the recording from 1,024 to 1,025 bytes. The old writer
switched compressors. The values and verdict still matched Rust, but
the saved bytes differed. Reading one fewer entry brought the recording
back under the limit. The [size checks](../../properties/README.md#how-many-entries-fit-in-the-same-space)
exercise both lengths.

The [native regression](src/test/java/dev/hegel/ShortDeflateTest.java) also checks the new upper boundary.
It stores the letters A through K twice inside one large integer.
The second copy points back 4,050 bytes. Matching the reference recording
requires the writer to represent that distance exactly.

The matcher follows hash chains in groups of three. It limits the search
to 43 groups for short matches and 11 when extending 32 or more bytes.
At 128 bytes it takes the current match without checking the next offset.
A 300-byte integer tape tests the special length-258 symbol.

For bounded sum lists the shrinker prioritizes passes that deleted
choices, then passes that changed values, then idle passes. Ties keep
their earlier order. The worker records completed list callbacks even
when a raised threshold lets the property pass. Public reproduction
still requires a failure.

The local [counted reducer](src/main/java/dev/hegel/CountedShrink.java)
uses the same [callback evaluation](src/main/java/dev/hegel/ShrinkTrials.java)
as the list reducer. It probes smaller counts, continues truncated prefixes
on independent child streams and reduces repeated elements together. The
worker uses the public draw method during generation and replay.

The [address replay check](../../properties/address_replay.py) uses
an unconditional failure after one IP address or UUID draw. The worker
returns the consumed choices, including bits overwritten by UUID
versioning. It rejects a missing final field. This check does not
exercise address shrinking.

The local `TestCase.branch()` extension creates a separate choice list
and a shared draw log. On replay `Tape.branch` scans past the subtree
and reserves an independent cursor for its child. The JSON worker maps
integer and Boolean generator spans to the portable labels, including
zero-width spans from interrupted probes. The nested integer reducer
uses the same callback evaluator as lists and counted draws.

[Sibling reduction](src/main/java/dev/hegel/SiblingShrink.java) uses the
scalar passes with a cache keyed by both coordinates in creation order.
[Paired reduction](src/main/java/dev/hegel/BranchPairShrink.java) follows
the search order of Aufheben's [Go engine](../go/clone_pair.go), including
interrupted deletions, coordinated offsets and sum-preserving transfers.
Java keeps the absolute values as `BigInteger` and searches signed
distances through 2⁶⁰. The property runs on every uncached trial.

## Generate by total

The [meter example](MAINTENANCE.md#why-does-sharing-the-limit-change-the-result)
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
use the sum of the consumed readings. The [native checks](src/test/java/dev/hegel/NativeTest.java)
exercise replay with a sum predicate.

## Signed pair histories

BranchPairShrink handles depth zero for equal bounds within ±2^60.
For fixed pairs with equal bounds spanning zero, check interrupted
deletions, sign changes, redistribution and zero probes after either
coordinate changes. Variable lengths remain outside this evidence.

See the [pinned integer passes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L357-L465)
and the [signed pair law](../../properties/signed_pair_history.py).

For signed lists of length two, a [successful sign change](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L91-L101)
can immediately lower both distances. After bisection stabilizes, the
[individual inspection](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/deletion.rs#L161-L211)
records the trial one step closer to zero without adopting it.

Forced Boolean replay consumes one source slot when present. A missing forced tail can be reconstructed. Ordinary draws still require a compatible record. The worker checks inclusive bounds on nested integer and Boolean tuples during replay. See [maintenance](MAINTENANCE.md#forced-boolean-replay).

### Binary32 overflow

Round the scaled interval before adding the floor. Restore the signed
endpoint on equality before narrowing. The tape retains the binary64
choice. See the [paired replay evidence](../../properties/README.md#rechecking-the-endpoint-repair)
and [native regression](MAINTENANCE.md).

The [scalar float replay comparison](../../properties/README.md#replaying-generated-winners) uses this path's native
draw and tape reader. It covers ordered windows, cancellation, signed
zeros and unordered NaNs. Only the oracle produced the search winners.

The [float tuple replay checks](../../properties/README.md#float-tuple-replay-repairs) exercise numeric and Boolean
leaves, including reached and skipped NaNs. The comparator uses exact decimal expansions for finite binary values. An additional invalid threshold between two valid requests verifies that a comparator exception cannot stand in for the intended assertion.

[Scalar and singleton replay](../../properties/README.md#scalar-and-singleton-repairs) checks endpoint precision
and numeric windows at finite maxima. The worker checks binary32 bounds before casting and compares scalar and tuple thresholds with the same numeric routine.
