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

## Single-integer replay

[The codec](lib/replay.dart) reads raw and zlib-compressed V1 tapes with
one integer. It accepts the ten legacy fixed-width tags and the signed
variable-length format. Output uses the shortest signed little-endian
encoding and a raw envelope. A different envelope can represent identical
choice bytes. The worker also supports affine projections of that first integer. It validates unused records, including nested clones. Multi-draw replay and automatic integer shrinking remain open.

## Mapped fields

`MappedInteger` adds a map span around the integer generator and its
primitive choice. Copy scheduling and duplicate detection use the raw
integer. The destination applies its own mapping to that integer. The
worker matched 48 varied-budget `affine-copies` histories at seed 1473073.

## Short integer recordings

[The short recording writer](lib/short_recording.dart) implements the
fixed DEFLATE codes below 48 bytes and dynamic codes through 1,024 bytes. It follows
the match selection of miniz_oxide 0.8.9 and the project's short-tape
implementation. See [the miniz license](LICENSE.miniz). All matching,
bit packing and checksums run in Dart. The reader accepts longer recordings.
The writer uses plain records above 1,024 bytes. If the code-length tree exceeds seven bits it falls back to the Dart zlib encoder, which can produce different bytes.
