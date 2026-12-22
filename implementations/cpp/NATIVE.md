# C++ implementation notes


**From scratch.** [Pinned hegeldev/hegel source](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/cpp) at `d5c3c7388768de8c039a46bc09edb44344ec438f` · [original binding report](../../baselines/reports/cpp.json)

The header implements the public generator subset directly. Integer sampling and reduction use local headers and GMP. No linked Hegel library is needed.

**Source evidence.** Compare the pinned include tree with `include/hegel/`. API names follow the frontend. The local check program exercises callbacks and replay. See the [Hegel license](LICENSE.hegel).

**Execution.** C ABI → [`include/hegel/hegel.h`](include/hegel/hegel.h) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/a8d9b4b5741b0c4469b1ba06c460eb9bd5fc2296).

**Scope.** The upstream type-erased generator interface and full test suite remain open.

## Inspect the implementation

See [the local guide](README.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py cpp --diff`.
The [comparison guide](PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.
