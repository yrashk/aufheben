# Odin implementation notes


**Native adaptation.** [Pinned deepankarsharma/hegel-odin source](https://github.com/deepankarsharma/hegel-odin/tree/19fa871022c614961d6f68794f0a13675f6a5086) at `19fa871022c614961d6f68794f0a13675f6a5086` · [original binding report](../../baselines/reports/odin.json)

Adapted generators, runner and test case APIs now use an Odin engine. System math and zlib remain.

**Source evidence.** The original test helper is unchanged. The generator tests retain selected bodies and the adapted public files carry notices. See the [license](LICENSE) and [engine notice](LICENSE.hegel).

**Execution.** Static libhegel → [`hegel/engine.odin`](hegel/engine.odin) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/071e570c808c1c56a2111721dd7913100527190d).

**Scope.** Full test parity and multiple failures remain open.

## Inspect the implementation

See [the local guide](README.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py odin --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.
