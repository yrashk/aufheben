# Nim implementation notes


**From scratch.**

This new Nim package exposes typed generators. Native stream, generation, reduction and wire modules implement the engine.

**Source evidence.** There is no earlier frontend tree to compare. The package uses bigints and zlib. Short compression follows miniz_oxide under LICENSE.miniz. See the [Hegel license](LICENSE.hegel).

**Native entry point.** [`src/aufheben.nim`](src/aufheben.nim) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/e5bdce26479876b9c39b5291958d5553903bff7a).

**Scope.** The verifier covers specific program shapes and budgets.

## Inspect the implementation

See [the local guide](README.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.
