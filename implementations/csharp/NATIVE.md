# C# implementation notes


**Native adaptation.** [Pinned hegeldev/hegel source](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/csharp) at `d5c3c7388768de8c039a46bc09edb44344ec438f` · [original binding report](../../baselines/reports/csharp.json)

The public API was adapted for a standalone .NET library. TestCase, Stream and Blob store choices, sample and replay in managed C#.

**Source evidence.** Compare upstream `src/Hegel/` with `Hegel/`. `Check/Tests.cs` adapts selected primitive and combinator examples. See the [Hegel license](LICENSE.hegel).

**Execution.** NativeMethods and LibraryLoader → [`Hegel/Property.cs`](Hegel/Property.cs) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/33e1170182503c6a25fb369a681e8a43313f326e).

**Scope.** Reporting, xUnit integration and general shrink behavior are incomplete.

## Inspect the implementation

See [the local guide](README.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py csharp --diff`.
The [comparison guide](PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.
