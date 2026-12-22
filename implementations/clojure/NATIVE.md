# Clojure implementation notes


**From scratch.** [Pinned aphyr/hegel-clj source](https://github.com/aphyr/hegel-clj/tree/6da98b8c715140eab3d84114f5d5fed25f62abc5) at `6da98b8c715140eab3d84114f5d5fed25f62abc5` · [original binding report](../../baselines/reports/clojure.json)

Clojure namespaces implement the public functions with a JVM-local stream, reducer and tape codec. The worker alone needs JSON support.

**Source evidence.** The API target is aphyr/hegel-clj. `upstream.sh` selects original test forms for a separate check. See the upstream EPL/GPL terms in the inventory. See the [Hegel license](LICENSE.hegel).

**Execution.** Java binding → [`src/hegel_clj/core.clj`](src/hegel_clj/core.clj) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/7185b39e6e0a072eb9bf513d1d2e419082fdfed5).

**Scope.** The upstream suite also exercises APIs and Java classes outside this subset.

## Inspect the implementation

See [the local guide](README.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py clojure --diff`.
The [comparison guide](PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.
