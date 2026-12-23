# Odin implementation notes


**Native adaptation.** This frontend retains code from [deepankarsharma/hegel-odin at `19fa8710`](https://github.com/deepankarsharma/hegel-odin/tree/19fa871022c614961d6f68794f0a13675f6a5086) and uses a native engine.

Adapted generators, runner and test case APIs now use an Odin engine. System math and zlib remain.

**Source evidence.** The original test helper is unchanged. The generator tests retain selected bodies and the adapted public files carry notices. See the [license](LICENSE) and [engine notice](LICENSE.hegel).

**Native entry point.** [`hegel/engine.odin`](hegel/engine.odin) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/071e570c808c1c56a2111721dd7913100527190d).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/odin.json).

**Scope.** Full test parity and multiple failures remain open.

## Collections and mutation

[collections.odin](hegel/collections.odin) retains the five typed factories
from the [pinned source](https://github.com/deepankarsharma/hegel-odin/blob/19fa871022c614961d6f68794f0a13675f6a5086/hegel/collections.odin).
The collection handle now points to per-case Odin state. Native draws
record continuation choices, rejection counts and forced decisions.
The list-size test retains its upstream body. The uniqueness test uses
integer map keys because the text generator is still missing.

[test_case.odin](hegel/test_case.odin) records span positions for the
mutation engine. [pair.odin](hegel/pair.odin) uses the existing Odin
scalar simplifier and follows the [Zig pair algorithm](../zig/src/shrink.zig).
[list_shrink.odin](hegel/list_shrink.odin) implements the variable-length
sum passes in Odin following the [TypeScript reducer](../typescript/src/list-shrink.ts).
It uses the same native scalar simplifier, case runner and choice stream as
the rest of this package. After each sweep the reducer prioritizes passes
that shortened the list, then passes that improved values, then idle
passes. Ties keep their previous order. Transferring values between
positions and lowering them together run as separate passes.
The [checker](check/collections.odin) composes the native primitives for
nested programs and sampling by position. No foreign engine runs these draws.

## Inspect the implementation

See [the local guide](README.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py odin --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.
