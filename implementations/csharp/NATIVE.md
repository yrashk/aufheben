# C# implementation notes


**Native adaptation.** This frontend retains code from [hegeldev/hegel at `d5c3c738`](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/csharp) and uses a native engine.

The public API was adapted for a standalone .NET library. TestCase, Stream and Blob store choices, sample and replay in managed C#.

**Source evidence.** Compare upstream `src/Hegel/` with `Hegel/`. `Check/Tests.cs` adapts selected primitive and combinator examples. See the [Hegel license](LICENSE.hegel).

**Native entry point.** [`Hegel/Property.cs`](Hegel/Property.cs) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/33e1170182503c6a25fb369a681e8a43313f326e).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/csharp.json).

**Scope.** Reporting, xUnit integration and general shrink behavior are incomplete.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py csharp --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

## Short replay bodies

The [native writer](Hegel/ShortDeflate.cs) follows the single-block encoding of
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

The [native regression](Check/Tests.cs) checks a 4,096-byte recording.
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
  --worker csharp 'dotnet ../implementations/csharp/Check/bin/Release/net8.0/Check.dll' \
  --out /tmp/csharp-signed.json
```

The local extension [DrawCounted](Hegel/CountedReducer.cs) uses the same
integer draws as the public generator. For a failure the engine probes
smaller counts through the callback, draws continuation suffixes on child
streams and reduces repeated values together. The comparison worker
preserves partial draws when a probe runs out of choices.

The [address replay check](../../properties/address_replay.py) uses
an unconditional failure after one IP address or UUID draw. The worker
returns the consumed choices, including bits overwritten by UUID
versioning. It rejects a missing final field. This check does not
exercise address shrinking.

## Independent child streams

[`TestCase.Clone()`](Hegel/TestCase.cs) is a local extension. Each clone takes
four state words from its parent and inherits its distribution parameters.
The callback sees public draws in call order, while replay stores each
child's choices at its creation point. [Scalar descent](Hegel/Scalar.cs) tries
deletions at each level and reports interrupted attempts. These algorithms
follow the pinned engine and Aufheben's V port. The short block writer
now follows the bounded hash search and lazy matches of miniz_oxide.

[ChildReducer](Hegel/ChildReducer.cs) follows the native Go and V
reducers. Distances from the closest legal zero remain arbitrary precision.
Pairs can transfer part of a sum between coordinates. Siblings reuse scalar
search in child creation order, caching a verdict against both values.
Structural cuts run the callback on the shortened tape, preserving the
drawn prefix, interrupted spans and acceptance marker. [Tests](Check/Tests.cs)
cover reversed siblings, nested limits, changed predicates and the
[fixed-zero probe](https://yrashk.com/aufheben/findings.html#F214).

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
use the sum of the consumed readings. The [native checks](Check/Tests.cs)
exercise replay with a sum predicate.
