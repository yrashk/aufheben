# Python implementation notes


**Native adaptation.** [Pinned hegeldev/hegel source](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python) at `d5c3c7388768de8c039a46bc09edb44344ec438f` · [original binding report](../../baselines/reports/python.json)

This port replaces the PyO3 extension with a Python module implementing the same bridge contract. The frontend runner and exports changed. The direct portable worker bypasses that runner, so the frontend worker is tested separately.

**Source evidence.** `upstream-native.pyi` matches the original stub. Compare `hegel/runner.py` and `hegel/__init__.py`. The top-level test files are retained, excluding the separate Hypothesis port. See the [license](LICENSE) and [engine notice](LICENSE.hegel).

**Execution.** PyO3 extension → [`hegel/_native.py`](hegel/_native.py) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/43c997cfc5e7941187ce9963f592a5bd6ab3a35e).

**Scope.** Some settings are ignored. Database, targeting, stateful behavior and general shrinking remain incomplete.

## Inspect the implementation

See [the local guide](README.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py python --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.
