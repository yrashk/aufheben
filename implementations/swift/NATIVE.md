# Swift implementation notes

## Swift nassersala

**Native adaptation.** [Pinned nassersala/hegel-swift source](https://github.com/nassersala/hegel-swift/tree/4aa279f81b67a4905a75ab9f6ebad1b86577b302) at `4aa279f81b67a4905a75ab9f6ebad1b86577b302` · [original binding report](../../baselines/reports/nassersala.json)

Selected generator code and API declarations use a shared Swift engine under `Sources/Aufheben/`. Each package supplies its own Hegel module.

**Source evidence.** Selected original test bodies are in `Tests/HegelTests/Original.swift`. The runner and settings were adapted. See the [license](nassersala/LICENSE) and [engine notice](LICENSE.hegel).

**Execution.** CHegel → [`nassersala/Sources/Hegel/Runner.swift`](nassersala/Sources/Hegel/Runner.swift) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/19c15d79732b38254d2871b254da139ed42c570f).

**Scope.** The two packages have distinct API and test coverage. Select one module per client.

## Swift Semantical

**Native adaptation.** [Pinned Semantical/hegel-swift source](https://github.com/Semantical/hegel-swift/tree/5ae3a97bbaa1829662be08beed6f4b5761a20b3f) at `5ae3a97bbaa1829662be08beed6f4b5761a20b3f` · [original binding report](../../baselines/reports/semantical.json)

Selected generator code and API declarations use a shared Swift engine under `Sources/Aufheben/`. Each package supplies its own Hegel module.

**Source evidence.** Selected original test bodies are in `Tests/HegelTests/Original.swift`. Gen, Generator and HegelError are byte-identical upstream files. See the [license](semantical/LICENSE) and [engine notice](LICENSE.hegel).

**Execution.** CHegel → [`semantical/Sources/Hegel/Property.swift`](semantical/Sources/Hegel/Property.swift) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/19c15d79732b38254d2871b254da139ed42c570f).

**Scope.** The two packages have distinct API and test coverage. Select one module per client.

## Inspect the implementation

See [the local guide](README.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py swift --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.
