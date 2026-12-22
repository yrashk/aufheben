# OCaml implementation notes


**From scratch.** [Pinned hegeldev/hegel source](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/ocaml) at `d5c3c7388768de8c039a46bc09edb44344ec438f` · [original binding report](../../baselines/reports/ocaml.json)

Local OCaml modules provide the public subset, stream, reducer and tape. Zarith and Camlzip supply arithmetic and compression.

**Source evidence.** The signature targets the original primitive API. Selected primitive examples in `check.ml` use a local exception helper. See the [Hegel license](LICENSE.hegel).

**Execution.** libhegel FFI → [`hegel.ml`](hegel.ml) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/f1e51b9f15b0b1a730b75421c155003b923fd226).

**Scope.** Source locations and labels are accepted but ignored.

## Inspect the implementation

See [the local guide](README.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py ocaml --diff`.
The [comparison guide](PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.
