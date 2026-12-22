# Java implementation notes


**Native adaptation.** [Pinned hegeldev/hegel source](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/java) at `d5c3c7388768de8c039a46bc09edb44344ec438f` · [original binding report](../../baselines/reports/java.json)

The JDK runner, stream and tape replace the native provider layer. Label hashing and filter limits are local.

**Source evidence.** The shared generator classes, tuple records, reports and exceptions include unchanged files. Recursive and UUID tests include selected upstream examples. See the [Hegel license](LICENSE.hegel).

**Execution.** Libhegel providers → [`src/main/java/dev/hegel/Hegel.java`](src/main/java/dev/hegel/Hegel.java) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/bc6dc8757ccbd1eb61fbff1693536645dafd3a02).

**Scope.** The JDK API subset has separate limits from the portable adapter, including optional nil UUID generation.

## Inspect the implementation

See [the local guide](README.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py java --diff`.
The [comparison guide](PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.
