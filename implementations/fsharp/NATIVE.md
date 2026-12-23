# F# implementation notes


**Native adaptation.** This frontend retains code from [hegeldev/hegel at `d5c3c738`](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/csharp) and uses a native engine.

The generator API and computation expression were adapted to a separate F# assembly with its own stream, reducers and replay.

**Source evidence.** Compare `src/Hegel.FSharp/Gen.fs` to `Hegel/Gen.fs`. Selected examples in Check derive from GenTests.fs. See the [Hegel license](LICENSE.hegel).

**Native entry point.** [`Hegel/Engine.fs`](Hegel/Engine.fs) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/71dd2af673da354f47ca4146b0416643e65b574b).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/fsharp.json).

**Scope.** The portable programs cover only a subset of the public API.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py fsharp --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

## Short replay bodies

The [native writer](Hegel/ShortDeflate.fs) follows the single-block encoding of
miniz_oxide 0.8.9 ([license](LICENSE.miniz)). It uses fixed codes below
48 bytes and computes dynamic codes through 8,192 bytes. Longer bodies
use the existing compressor. Exact output there is still unverified.
See the [patterned replay checks](../../properties/README.md#patterned-replay-bodies).

**What changed after 1,024 bytes?** With 96 readings, widening one
integer pushed the recording from 1,024 to 1,025 bytes. The old writer
switched compressors. The values and verdict still matched Rust, but
the saved bytes differed. Reading one fewer entry brought the recording
back under the limit. The [size checks](../../properties/README.md#how-many-entries-fit-in-the-same-space)
exercise both lengths.

The [native regression](Check/Program.fs) checks a 4,096-byte recording.
It stores the letters A through K twice inside one large integer.
The second copy points back 4,050 bytes. Matching the reference recording
requires the writer to represent that distance exactly. Two counted
sequences also repeat the first reading after 5,579 and 8,171 bytes.
The longer example fills the 8,192-byte body. The writer uses DEFLATE
distance codes 24 and 25 for these two copies.

**Why compare compressed bytes?** The 31 readings in the
[signed-list regression](../../properties/README.md#replay-signed-lists-across-a-compression-boundary)
come back unchanged even if a different compressor writes the recording.
An exact replay also preserves the recording itself. Here a code in the
DEFLATE header would need eight bits. The native writer redistributes code
lengths to fit seven bits and uses symbol order to break frequency ties.

After `./test.sh`, run this from `properties/` with the oracle environment
active. The `raised` case checks that increasing the failure threshold by
one makes the property pass while the recording stays identical.

```sh
python signed_lists.py --group reduced --change raised \
  --worker fsharp 'dotnet ../implementations/fsharp/Check/bin/Release/net8.0/Check.dll' \
  --out /tmp/fsharp-signed.json
```

## Counted sequences

The [generator](Hegel/Gen.fs) and [reducer](Hegel/Counted.fs) are
Aufheben extensions in F#. The engine runs the callback on shorter
prefixes and fresh suffixes to find the smallest failing count. It
lowers repeated values together in first-occurrence order and records
incomplete probes. See [the example and limits](MAINTENANCE.md#counted-sequences).

The [address replay check](../../properties/address_replay.py) replays
an unconditional IP address or UUID failure through the same generator
as the original draw. It checks the consumed tape in both formats and
rejects a missing field. General address shrinking remains unverified.

## Independent child streams

[`TestCase.Clone()`](Hegel/Engine.fs) is a local extension. Each clone takes
four state words from its parent and inherits its distribution parameters.
The callback sees public draws in call order, while replay stores each
child's choices at its creation point. [Scalar descent](Hegel/Scalar.fs) tries
deletions at each level and reports interrupted attempts. [Pair reduction](Hegel/ChildShrink.fs)
coordinates changes within one child and reuses scalar passes across
siblings. Its cache keys include both values so a change in one sibling
can alter how the other shrinks. These algorithms follow the pinned engine
and Aufheben's V and Go ports. The short block writer
now follows the bounded hash search and lazy matches of miniz_oxide.

## Nested weighted Boolean draws

The original worker dispatched weighted Booleans only at the top level.
Its recursive compiler rejected all 96 programs inserting weighted or
forced flags into tuples. Both paths now compile through
`Gen.weightedBool`. The worker matched all 192 tuple histories and all
384 scalar Boolean probes, including decisions at adjacent probabilities.
The native seed-3 regression checks nested output order and the positions
of the two forced markers.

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
use the sum of the consumed readings. The [native checks](Check/Program.fs)
exercise replay with a sum predicate.
