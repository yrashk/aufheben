# TypeScript implementation notes


**Native adaptation.** This frontend retains code from [hegeldev/hegel at `d5c3c738`](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/typescript) and uses a native engine.

The frontend exports, generators and build configuration are adapted to run compiled TypeScript with Node built-ins. The stream, shrinking and replay modules are local.

**Source evidence.** Eight original test files match byte-for-byte, including arrays, binary, integers and text. Compare the entry point and generators for the implementation changes. See the [Hegel license](LICENSE.hegel).

**Native entry point.** [`src/index.ts`](src/index.ts) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/f81e0cbf1ebd9174f33472364a9eaa5cef8a46d8).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/typescript.json).

**Scope.** The portable worker exercises a subset of generator and runner behavior.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py typescript --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

## Short replay bodies

The [native writer](src/short-deflate.ts) follows the single-block encoding of
miniz_oxide 0.8.9 ([license](LICENSE.miniz)). It uses fixed codes below
48 bytes and computes dynamic codes through 8,192 bytes. A 31-integer
regression from seed 713414 forces an eight-bit code in a header that allows
only seven. The writer redistributes code lengths to fit that limit and
checks the 15-bit limit for literals and distances. Longer bodies use the
platform compressor, where exact bytes remain unverified. See the
[patterned replay checks](../../properties/README.md#patterned-replay-bodies).

The matcher follows hash chains in groups of three. It limits the search
to 43 groups for short matches and 11 when extending 32 or more bytes.
At 128 bytes it takes the current match without checking the next offset.
A 300-byte integer tape tests the special length-258 symbol.

For bounded sum lists the shrinker prioritizes passes that deleted
choices, then passes that changed values, then idle passes. Ties keep
their earlier order. The worker records completed list callbacks even
when a raised threshold lets the property pass. Public reproduction
still requires a failure.

The native extension [drawCounted](src/index.ts) draws an integer count
and separate integers without list continuation bits. Its [reducer](src/counted.ts)
learns the smallest failing count by calling the property. It records
incomplete suffixes, tries equal elements together and allocates a fresh
child stream for each continuation. The worker uses this same API.
Generation caps the maximum count at 65. Replay allows a safe integer
maximum and checks that the count fits in the remaining tape before
allocating space for the suffix. Each element must still satisfy the
current bound. [Regression tests](tests/counted.test.ts) exercise a
two-element suffix and a truncated recording with a very large count.

The [address replay check](../../properties/address_replay.py) uses
an unconditional failure after one IP address or UUID draw. The worker
returns the consumed choices, including bits overwritten by UUID
versioning. It rejects a missing final field. This check does not
exercise address shrinking.

## Cloned streams

The local `TestCase.clone()` extension reserves a choice slot on the
parent and draws from an independent child. The child inherits the
parent's integer and float distributions. The observer uses the pinned
Python generator and primitive labels for integer and Boolean spans.
[The reducer](src/clones.ts) follows the same passes as the project's
native Ruby implementation. It keeps bounds, rank calculations and
candidate values in TypeScript `bigint`. The [native tests](tests/clones.test.ts)
exercise both child creation order and the callback's draw order.

### Replay by total

The `counted-sum` replay path reuses the counted reader. Divisibility and
both failure bounds apply to the consumed readings’ sum. The leading
count and unused suffix contribute nothing. With `shrink: false`,
generation stops at the first failure. The worker turns off `shrinkCounted` when calling `execute`.
With `shrink: true` and `fail_at: 0`, the counted reducer can reach an
empty packet. Complete probes use the sum, interrupted probes retain
their partial tape. A positive threshold of one
also works when the first failing packet starts with a positive reading.
This subset uses maxima through ten without filtering. After retaining
one reading, the reducer can lower it to one. A first reading of zero
and thresholds above one remain open.

## Wide affine products

TypeScript uses bigint for comparing mapped integers in nested replay windows. Forced Boolean draws replace a source record or extend a missing tail. Ordinary choices still need a compatible record. See [maintenance](MAINTENANCE.md#wide-affine-products).

### Binary32 overflow

Round the scaled interval before adding the floor. Restore the signed
endpoint on equality before narrowing. The tape retains the binary64
choice. See the [paired replay evidence](../../properties/README.md#rechecking-the-endpoint-repair)
and [native regression](MAINTENANCE.md).

The [scalar float replay comparison](../../properties/README.md#replaying-generated-winners) uses this path's native
draw and tape reader. It covers ordered windows, cancellation, signed
zeros and unordered NaNs. Only the oracle produced the search winners.

The [float tuple replay checks](../../properties/README.md#float-tuple-replay-repairs) exercise numeric and Boolean
leaves, including reached and skipped NaNs. Mixed number and bigint relations preserve the large integer bound.
