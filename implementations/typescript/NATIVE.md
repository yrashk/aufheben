# TypeScript implementation notes


**Native adaptation.** [Pinned hegeldev/hegel source](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/typescript) at `d5c3c7388768de8c039a46bc09edb44344ec438f` · [original binding report](../../baselines/reports/typescript.json)

The frontend exports, generators and build configuration are adapted to run compiled TypeScript with Node built-ins. The stream, shrinking and replay modules are local.

**Source evidence.** Eight original test files match byte-for-byte, including arrays, binary, integers and text. Compare the entry point and generators for the implementation changes. See the [Hegel license](LICENSE.hegel).

**Execution.** Native library or Wasm → [`src/index.ts`](src/index.ts) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/f81e0cbf1ebd9174f33472364a9eaa5cef8a46d8).

**Scope.** The portable worker exercises a subset of generator and runner behavior.

## Inspect the implementation

See [the local guide](README.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py typescript --diff`.
The [comparison guide](PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.
