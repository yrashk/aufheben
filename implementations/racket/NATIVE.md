# Racket implementation notes


**From scratch.**

This new Racket library provides generator and property APIs with native sampling, reduction and replay.

**Source evidence.** There is no earlier frontend tree to compare. The verifier and worker are separate from the engine. Short compression follows miniz_oxide under LICENSE.miniz. See the [Hegel license](LICENSE.hegel).

**Native entry point.** [`engine.rkt`](engine.rkt) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/e6660ee04b5d596241ae41da6ec9df3bb145b9ab).

**Scope.** The portable program interpreter covers a bounded set of predicates.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

The list reducer follows the stable pass priorities in libhegel 0.53.8
(`libhegel/src/native/shrinker/scheduling.rs`). After each sweep, passes
that removed choices run first, followed by those that improved values,
then idle passes. Equal priorities retain the last sweep's order. Moving
value between two elements has a separate priority from lowering both.
This covers the retained integer-list cases. It does not implement every
upstream pass or its stochastic retry policy.

[Address constructors](hegel.rkt) use native Racket exact integers for
network and UUID fields. The [worker](worker.rkt) now dispatches IPv4,
IPv6 and UUID replay requests to the existing [composite runner](composite.rkt).
It previously rejected these requests before reaching the decoder.
The replay probe uses an unconditional failure. Native callers can
supply their own predicate on the same tape.

## Counted sums on replay

The `counted-sum` constructor builds a replay specification. Its
`#:sized?` option shares the upper bound across the recorded count.
Native replay reports a filtered total as `reject`.
The `counted-sum` worker applies divisibility and the inclusive failure
interval to the sum of the readings. A zero count gives a sum of zero.
Replay returns an error for filtered totals and keeps the count
in the recording. To keep the first failure, set `shrink: false`,
`lo = 0`, `hi` from 1 through 10 and budgets from 1 through 24.
Filtered draws count toward the health check. A failure triggers four
unreported confirmations and a final replay.

[Empty basket shrinking](examples/README.md#shrink-to-an-empty-basket) requires
`shrink: true`, `lo = 0`, `fail_at = 0` and an interval that includes
zero. With budgets 2 through 33, `hi` can range from 0 to 65. With
one random draw, the upper limit is 10.

[One retained price](examples/README.md#keep-one-price) covers `shrink: true`,
`fail_at = 1`, `lo = 0` and `hi` from 1 through 10. The first failing
packet must start with a positive price, and one must fail on its own.
[Lowering a larger price](examples/README.md#lower-the-first-price) restarts
the count probes with that price reduced to one. Deleting the original
count gives two interrupted reads unless it equals the first price.
A zero first price and higher failure thresholds remain unsupported.

## Signed pair histories

The child pair search in shrink.rkt also handles two list elements.
For fixed pairs with equal bounds spanning zero, check interrupted
deletions, sign changes, redistribution and zero probes after either
coordinate changes. Variable lengths remain outside this evidence.

See the [pinned integer passes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L357-L465)
and the [signed pair law](../../properties/signed_pair_history.py).

For signed lists of length two, a [successful sign change](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L91-L101)
can immediately lower both distances. After bisection stabilizes, the
[individual inspection](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/deletion.rs#L161-L211)
records the trial one step closer to zero without adopting it.

Forced Boolean replay consumes one source slot when present. A missing forced tail can be reconstructed. Ordinary draws still require a compatible record. The worker checks inclusive bounds on nested integer and Boolean tuples during replay. See [maintenance](MAINTENANCE.md#forced-boolean-replay).

The public `floats` generator and JSON worker share the native sampler
and width conversion in [floats.rkt](floats.rkt). The public constructor
returns flonums to callbacks. The worker retains its tagged binary64
representation. Replay preserves the original choice even when the
callback receives a zero after narrowing.

The [scalar float replay comparison](../../properties/README.md#replaying-generated-winners) uses this path's native
draw and tape reader. It covers ordered windows, cancellation, signed
zeros and unordered NaNs. Only the oracle produced the search winners.

The [float tuple replay checks](../../properties/README.md#float-tuple-replay-repairs) exercise numeric and Boolean
leaves, including reached and skipped NaNs. The comparator stops at the first unequal field and propagates an unordered result through nested products.

[Scalar and singleton replay](../../properties/README.md#scalar-and-singleton-repairs) checks endpoint precision
and numeric windows at finite maxima. Wire programs now reject inexact binary32 endpoints before opening the interval, as the public constructor already did.
