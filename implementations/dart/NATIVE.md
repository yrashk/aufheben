# Dart implementation notes

**From scratch.** [lib/hegel.dart](lib/hegel.dart) implements the runner,
SplitMix64, xoshiro256++, per-case parameter draws and bounded sampling
on the Dart VM. The worker uses the SDK JSON codec. There is no upstream
binding, native extension or external runtime engine.

## Numbers and addresses

The sampler combines per-case gamma weights, landmarks and an inverse
distribution. It uses Dart `BigInt` for arithmetic on integer choices.
The worker tags magnitudes of at least 2⁶³ with their decimal strings.
The positive exponential reduction follows [SunPro](LICENSE.expm1).
The IPv4 and IPv6 tables retain Hegel's network order under
[its MIT license](LICENSE.hegel). A UUID wraps two draws in one generator.
Its fields do not participate in the copy schedule for independent tuple
elements. Address generation has no failure replay support yet.

## Floating-point generation

[The sampler](lib/floats.dart) uses the 17 category weights prepared from
the per-case stream. It steps past excluded endpoints at the requested
width before deciding whether subnormals fit. A raw binary64 draw stays
on the tape even when the property sees a rounded binary32 value. The
worker preserves signed zeros and NaN payloads as bit patterns. The worker accepts
raw or zlib-compressed single-float tapes. Shrinking remains open.

## Dependent integers

The product runner compares the original constraints before copying
a field. As it consumes a proposed tape, it recomputes the bounds of
`BetweenPrevious()` from the two values actually used. Copying one
endpoint over the other can reduce the interval to a single value.

## Beyond signed 128-bit bounds

When either bound exceeds the signed 128-bit range the sampler keeps
endpoints and offsets as Dart `BigInt` values. In the central part of the
distribution, a floating-point quantile selects the bit length. The
remaining bits come from random bytes, with rejection above the allowed
maximum. Only the argument to the distribution is capped at the largest
finite double. The integer bounds and the recorded values stay exact.

## Integer replay

[The codec](lib/replay.dart) reads raw and zlib-compressed V1 tapes.
It accepts the ten legacy fixed-width tags and the signed variable-length
format. Output uses the shortest signed little-endian encoding and the
short recording writer below. The worker supports scalar integers and
nested integer tuples, including affine projections. It checks unused
records, including nested clones.

`replayIntegerList` accepts a fixed length and inclusive `BigInt` bounds.
The length supplies no extra choice. The reader asks for each interval
as it consumes a value, so a short recording fails without allocating
space for the requested length. The worker reports a single list draw,
one choice node per element and a recording of the consumed prefix. It
compares the exact sum with an inclusive failure window starting at
`fail_at` and optionally ending at `fail_through`.

`replayBoundedIntegerList` also accepts different minimum and maximum
lengths. It records forced decisions before the minimum and at the
maximum. A forced decision consumes any complete slot, even one of
another type. The final forced stop can be missing. Optional decisions
must consume Booleans. `boundedIntegerRecording` writes the decisions
actually taken, including the stop. Both methods use the original
integer-only format for equal length bounds.

Run `dart test.dart` to check changed length and sum bounds, rejected
optional markers and exact replay of a missing forced stop. List
generation and automatic shrinking remain open.

## Mapped fields

`MappedInteger` adds a map span around the integer generator and its
primitive choice. Copy scheduling and duplicate detection use the raw
integer. The destination applies its own mapping to that integer. The
worker matched 48 varied-budget `affine-copies` histories at seed 1473073.

## Short integer recordings

[The short recording writer](lib/short_recording.dart) implements the
fixed DEFLATE codes below 48 bytes and dynamic codes through 8,192 bytes. It follows
the match selection of miniz_oxide 0.8.9 and the project's short-tape
implementation. See [the miniz license](LICENSE.miniz). All matching,
bit packing and checksums run in Dart. The reader accepts longer recordings.
The writer caps the code lengths at 15 bits for data and seven bits for
the header. It redistributes longer codes in frequency and symbol order
as miniz_oxide does. Above 8,192 bytes it uses plain records, which can
differ from the reference.

### Counted replay

`replayCounted` reads a zero-based count and checks the remaining
record count before iterating. The worker saves only the count and
consumed readings. See [the example](examples/counted.dart) and run
`dart test.dart` for changed bounds, missing readings and removed
scalar predicates.

[`generateCounted`](lib/hegel.dart) supports zero-based counts through 65,
shared bounds and divisibility filters. Its observer sees rejected tapes
as well as passes. Run `dart test.dart` for copy and filter regressions.

[`checkReadingCount`](lib/counted.dart) checks a lower bound on sample
length. `minimumExclusive: 0` requires at least one reading. The observer
sees the first failure, repeat attempts, interrupted and accepted probes
and the final sample. The worker serializes the final tape for replay.
By default the empty sample fails. With `allowEmpty: true`, an unfiltered maximum of 1–10 and a positive threshold, the reducer keeps one reading. See [examples/single.dart](examples/single.dart).

[`examples/pairs.dart`](examples/pairs.dart) uses `ignoreBelow` to change the lower end
of the failure interval. The first admissible count in that interval
determines the smallest failing batch. Positive minima support maxima
through ten. All lengths share a cache of attempted tapes. Explicit
retries still produce callbacks even if the readings repeat. See
[examples/groups.dart](examples/groups.dart) for a count that also appears as a reading.
The predicate currently depends on length alone.

The `counted-sum` replay callback adds the values returned by
`replayCounted` using `BigInt`. Filters and both failure bounds apply
to this total. Generation with `shrink: false`
uses `checkReadingTotal` and the same copy schedule as length checks.
With `shrink: true` and `fail_at: 0`, the counted reducer can reach an
empty packet. Complete probes use the sum, interrupted probes retain
their partial tape. A positive threshold of one
also works when the first failing packet starts with a positive reading.
This subset uses maxima through ten without filtering. After retaining
one reading, the reducer can lower it to one. A first reading of zero
and thresholds above one remain open.
