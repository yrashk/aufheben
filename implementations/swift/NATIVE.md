# Swift implementation notes

## Swift nassersala

**Native adaptation.** This frontend retains code from [nassersala/hegel-swift at `4aa279f8`](https://github.com/nassersala/hegel-swift/tree/4aa279f81b67a4905a75ab9f6ebad1b86577b302) and uses a native engine.

Selected generator code and API declarations use a shared Swift engine under `Sources/Aufheben/`. Each package supplies its own Hegel module.

The [wide integer generator](nassersala/Sources/Hegel/Gen.swift) adds an Aufheben-specific Int128 entry point. Signed 64-bit intervals continue through `Gen<Int64>.int(in:)`.

**Source evidence.** Selected original test bodies are in `Tests/HegelTests/Original.swift`. The runner and settings were adapted. See the [license](nassersala/LICENSE) and [engine notice](LICENSE.hegel).

**Native entry point.** [`nassersala/Sources/Hegel/Runner.swift`](nassersala/Sources/Hegel/Runner.swift) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/19c15d79732b38254d2871b254da139ed42c570f).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/nassersala.json).

**Scope.** The two packages have distinct API and test coverage. Select one module per client.

## Swift Semantical

**Native adaptation.** This frontend retains code from [Semantical/hegel-swift at `5ae3a97b`](https://github.com/Semantical/hegel-swift/tree/5ae3a97bbaa1829662be08beed6f4b5761a20b3f) and uses a native engine.

Selected generator code and API declarations use a shared Swift engine under `Sources/Aufheben/`. Each package supplies its own Hegel module.

**Source evidence.** Selected original test bodies are in `Tests/HegelTests/Original.swift`. Gen, Generator and HegelError are byte-identical upstream files. See the [license](semantical/LICENSE) and [engine notice](LICENSE.hegel).

**Native entry point.** [`semantical/Sources/Hegel/Property.swift`](semantical/Sources/Hegel/Property.swift) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/19c15d79732b38254d2871b254da139ed42c570f).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/semantical.json).

**Scope.** The two packages have distinct API and test coverage. Select one module per client.

## Inspect the implementation

See [the local guide](README.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py swift --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.
