# Rust implementation notes


**From scratch.** [Pinned hegeldev/hegel source](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/rust) at `d5c3c7388768de8c039a46bc09edb44344ec438f` · [original binding report](../../baselines/reports/rust.json)

The independent hegeltest package exports hegel. Its procedural macro, stream, reducer and blob codec run without the reference crate.

**Source evidence.** Two distribution tests adapt upstream examples and omit database and health settings. Compare the two macro definitions to inspect the narrower signature. See the [Hegel license](LICENSE.hegel).

**Execution.** hegeltest-c → [`src/lib.rs`](src/lib.rs) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/909795bc317e0760981ad83abe3cd6c7ad84c885).

**Scope.** The attribute macro and public generator set are partial.

## Inspect the implementation

See [the local guide](README.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py rust --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

The local `generators::big_integers` extension uses Dashu for arithmetic.
[Sampling](src/stream.rs), [scalar reduction and replay](src/lib.rs) and
the [worker](src/bin/check.rs) are local. The public extension takes two
inclusive bounds. See [native tests](tests/native.rs) for examples.
