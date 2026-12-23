# C# implementation notes


**Native adaptation.** This frontend retains code from [hegeldev/hegel at `d5c3c738`](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/csharp) and uses a native engine.

The public API was adapted for a standalone .NET library. TestCase, Stream and Blob store choices, sample and replay in managed C#.

**Source evidence.** Compare upstream `src/Hegel/` with `Hegel/`. `Check/Tests.cs` adapts selected primitive and combinator examples. See the [Hegel license](LICENSE.hegel).

**Native entry point.** [`Hegel/Property.cs`](Hegel/Property.cs) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/33e1170182503c6a25fb369a681e8a43313f326e).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/csharp.json).

**Scope.** Reporting, xUnit integration and general shrink behavior are incomplete.

## Inspect the implementation

See [the local guide](README.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py csharp --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

## Short replay bodies

The [native writer](Hegel/ShortDeflate.cs) follows the single-block encoding of
miniz_oxide 0.8.9 ([license](LICENSE.miniz)). It uses fixed codes below
48 bytes and computes dynamic codes through 1,024 bytes. Longer bodies and
exceptional code tables use the existing compressor. Exact output there
is still unverified. See the [patterned replay checks](../../properties/README.md#patterned-replay-bodies).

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
