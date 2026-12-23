# Nim implementation notes


**From scratch.**

This new Nim package exposes typed generators. Native stream, generation, reduction and wire modules implement the engine.

**Source evidence.** There is no earlier frontend tree to compare. The package uses bigints and zlib. Short compression follows miniz_oxide under LICENSE.miniz. See the [Hegel license](LICENSE.hegel).

**Native entry point.** [`src/aufheben.nim`](src/aufheben.nim) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/e5bdce26479876b9c39b5291958d5553903bff7a).

**Scope.** The verifier covers specific program shapes and budgets.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

The [Nim list reducer](src/hegel/shrink.nim) follows
`delete_between_repeats` in libhegel 0.53.8
(`libhegel/src/native/shrinker/deletion.rs`). Compare the
[Go implementation](../go/shrink.go). The search uses typed choice values
to find the previous window and verifies full node equality, including
forced markers, before proposing a cut. All probes run in Nim.

List pass ordering follows libhegel 0.53.8
(`libhegel/src/native/shrinker/scheduling.rs`) and the
[Go reducer](../go/shrink.go) at 1af9d12. Each sweep groups passes by
whether they shortened the tape, improved values, or made no progress.
Within each group, the previous order is preserved. Nim records length
and the number of accepted improvements before each pass. Transferring
an amount between two elements and lowering both together have separate
priorities. General stochastic scheduling remains outside this subset.

The [tree sampler](src/hegel/tree.nim) reads a recorded retry decision
even when replay has no random stream. Forced stops take priority.
The [worker](worker.nim) checks the consumed choices before returning
a failure blob, including abandoned attempts and excluding unused suffixes.

The local [IPv4](src/hegel/ipv4.nim) and [IPv6](src/hegel/ipv6.nim)
field readers now consume replay prefixes. Both share a raw integer
operation that preserves the choice without marking a copyable span.
The IPv6 and UUID paths use bigints to split wide fields into two limbs
after checking the allowed number of bits.

## Dependent integers beyond a machine word

Two endpoints can each fit a different machine type. The worker selects
a representation that holds the entire interval before drawing either
endpoint. If neither signed nor unsigned 64-bit integers suffice, it
uses Nim `BigInt` values for all three draws. The tests compare offsets
from three different starting points, including 2¹¹⁵³.

### Replay a total

[The event callback](src/hegel/generation.nim) adds the integer
choices after index zero with `BigInt`. [The worker](worker.nim)
returns the checked prefix even when a raised threshold passes.
[The native tests](tests/check.nim) also change the divisor to
exercise rejection.
The [`counted-sum` example](MAINTENANCE.md#which-readings-enter-the-total)
shows how to change the predicate on a saved packet.

### Generate packet totals

[`generate`](src/hegel/generation.nim) replays the failing choices
through the same callback four times, then once with complete choice
nodes. The [tests](tests/check.nim) compare this result with the
shared budget on the same seed.

For `shrink: false`, use a nonnegative `fail_at`, `lo = 0`,
`hi` from 1 through 10 and a budget from 1 through 24. Optional
`multiple_of` filters totals before testing the inclusive failure window.

With `shrink: true` and `fail_at = 0`, the empty packet always fails. After five confirmations, the counted reducer
checks each complete proposal against the sum and reports interrupted
proposals before filtering. The maximum count may reach 65 for budgets
above one. A single random case supports maxima through 10.

### Keep one unit

[`shrinkCounted`](src/hegel/shrink.nim) also supports
`fail_at = 1` when `hi` is 1 through 10, no filter excludes one and
the first failing packet starts with a positive reading. When that
reading exceeds one, the reducer tries it twice as a count without
drawing a suffix, unless it equals the initial count. It then accepts
`[1,1]` and sweeps twice, skipping cached singletons. A leading one
needs only one sweep. Other positive minima remain unsupported.
