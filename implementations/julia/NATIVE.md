# Julia implementation notes


**From scratch.**

A new Julia package provides generators and check. Native modules implement generation, shrinking and replay.

**Source evidence.** There is no earlier frontend tree to compare. The worker and verifier use JSON.jl. Short compression follows miniz_oxide under LICENSE.miniz. See the [Hegel license](LICENSE.hegel).

**Native entry point.** [`src/Aufheben.jl`](src/Aufheben.jl) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/91ac3a12f2c652f60b06e8350d02d3df1078fda9).

**Scope.** The tested program families and public generator API have different coverage.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

The [list reducer](src/shrink.jl) follows the repeated-window deletion
order of libhegel 0.53.8 in `libhegel/src/native/shrinker/deletion.rs`.
Compare the [native Go implementation](../go/shrink.go). Julia groups
windows by position parity as well as value because an integer one
compares equal to a Boolean true.

List and scalar shrink passes use the stable priority order described by
libhegel 0.53.8 in `libhegel/src/native/shrinker/scheduling.rs`. The Julia
scheduler follows the [Go](../go/shrink.go) and [Racket](../racket/shrink.rkt)
ports. Each sweep promotes passes that removed choices, then those that
lowered values. Within each group the previous order is preserved.
A transfer between two list elements runs independently from attempts
to lower them together. The portable sum checks cover deterministic
passes and leave general callback scheduling open.

### Recursive replay

A recorded retry can discard a completed tree. Replay consumes the retry
flag even without a random source and retains the discarded choices in
the trace. The regression tape first yields `-2`, then returns `[3, 0]`
after all 11 choices. See the [replay checks](../../properties/README.md#recursive-failure-replay).

### IP and UUID replay

The [IPv4](src/ipv4.jl) and [IPv6](src/ipv6.jl) generators originally
sampled components directly and used their minimum when no random stream
was available. This bypassed the tape during replay. Both now use the
[integer field reader](src/generation.jl) for network selection, octets,
hosts and UUID words. Only a fresh draw invokes the sampler. The reader
checks types and bounds before a field reaches a predicate, without
opening a separate mutation span for each component. The [worker](worker.jl)
routes these probes through the native failure check.

### Replay by total

The `counted-sum` replay path reuses the counted reader. Divisibility and
both failure bounds apply to the consumed readings’ sum. The leading
count and unused suffix contribute nothing. With `shrink: false`,
generation stops at the first failure. The runner uses the same strict confirmation loop as unshrunk stream failures.
With `shrink: true` and `fail_at: 0`, the counted reducer can reach an
empty packet. Complete probes use the sum, interrupted probes retain
their partial tape. A positive threshold of one
also works when the first failing packet starts with a positive reading.
This subset uses maxima through ten without filtering. After retaining
one reading, the reducer can lower it to one. A first reading of zero
and thresholds above one remain open.
