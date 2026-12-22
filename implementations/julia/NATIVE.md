# Julia implementation notes


**From scratch.**

A new Julia package provides generators and check. Native modules implement generation, shrinking and replay.

**Source evidence.** There is no earlier frontend tree to compare. The worker and verifier use JSON.jl. Short compression follows miniz_oxide under LICENSE.miniz. See the [Hegel license](LICENSE.hegel).

**Native entry point.** [`src/Aufheben.jl`](src/Aufheben.jl) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/91ac3a12f2c652f60b06e8350d02d3df1078fda9).

**Scope.** The tested program families and public generator API have different coverage.

## Inspect the implementation

See [the local guide](README.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.
