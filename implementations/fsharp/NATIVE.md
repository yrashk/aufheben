# F# implementation notes


**Native adaptation.** [Pinned hegeldev/hegel source](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/csharp) at `d5c3c7388768de8c039a46bc09edb44344ec438f` · [original binding report](../../baselines/reports/fsharp.json)

The generator API and computation expression were adapted to a separate F# assembly with its own stream, reducers and replay.

**Source evidence.** Compare `src/Hegel.FSharp/Gen.fs` to `Hegel/Gen.fs`. Selected examples in Check derive from GenTests.fs. See the [Hegel license](LICENSE.hegel).

**Execution.** C# TestCase → [`Hegel/Engine.fs`](Hegel/Engine.fs) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/71dd2af673da354f47ca4146b0416643e65b574b).

**Scope.** The portable programs cover only a subset of the public API.

## Inspect the implementation

See [the local guide](README.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py fsharp --diff`.
The [comparison guide](PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.
