# Lua implementation notes

**From scratch.** The public interface in [hegel.lua](hegel.lua) uses
Lua callbacks and methods on a case. It introduces a new API.

The Lua engine implements SplitMix64 seeding, xoshiro256++, per-case
sampling and V1 recordings in the host language. The [inflater](inflate.lua)
reads zlib streams. [The writer](short_deflate.lua) uses one fixed or dynamic Huffman block when
shorter than the raw record. It follows the match order in the
[Python model](../python/hegel/short_deflate.py). See the
[miniz notice](LICENSE.miniz). Payloads over 8192 bytes remain raw.
[stream.lua](stream.lua) follows the sampling rules in the
[Julia implementation](../julia/src/stream.jl). The positive tail calculation includes the [SunPro notice](LICENSE.expm1). The wire format follows
[the reference protocol](../../fixtures/README.md). See the
[Hegel license](LICENSE.hegel). There is no runtime dependency on another
port or on libhegel.

[Maintenance notes](MAINTENANCE.md) give commands, evidence and limits.

[Single-integer reduction](shrink.lua) follows the pass schedule and cache
in the [Aufheben Python model](../python/hegel/shrink.py) and
[C implementation](../c/scalar.inc). The Lua engine runs callbacks directly
and replays the final blob. Its signed ranks support distances through
2⁶² − 1. For narrow tail intervals the sampler uses two 64-bit words and
32-bit partial products to reproduce the inclusive i128 draw. These are
native Lua implementations. No other port is loaded.

[List search](list_shrink.lua) translates the
[Kotlin list passes](../kotlin/Aufheben.kt) and
[Java list reducer](../java/src/main/java/dev/hegel/ListShrink.java).
It uses Lua's integer minimizer, generator stream, callback runner and
recording encoder. A [bounded shrink prefix](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3345-L3374)
can interrupt before a forced marker. Explicit blob replay can still
supply that marker. There is no JVM dependency.

For a fixed signed pair, the list reducer shares Lua's scalar rank and
index mapping. It follows the [Python pair passes](../python/hegel/shrink.py)
and the pinned [sign replacement](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L142-L165)
and [individual inspection](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/deletion.rs#L161-L211).
The ratio pass uses integer long division to avoid overflowing the product.

Forced Boolean replay consumes one source slot when present. A missing forced tail can be reconstructed. Ordinary draws still require a compatible record. The worker checks inclusive bounds on nested integer and Boolean tuples during replay. See [maintenance](MAINTENANCE.md#forced-boolean-replay).

## Mapped values and narrow pools

The worker computes affine projections with signed decimal columns
in [projection.lua](projection.lua). The generated input choice remains a Lua
integer. Coefficients and results can use the tagged wire format.
The narrow sampler draws from a sorted union of the two landmark
sets. Wider intervals keep the two categories separate. See
[maintenance](MAINTENANCE.md#wide-projections-and-overlapping-integer-pools).

## Wide replay

[Recording](recording.lua) reads fixed-width signed and unsigned choices
and length-prefixed two’s-complement integers. [Projection](projection.lua)
uses base 10⁹ limbs for conversion between bytes and decimal magnitudes.
A replayed integer outside Lua's signed range has the form
`{"integer", decimal_string}`. Use `projection.compare(a,b)` to order a
mixed pair. The engine checks the next choice against the current bounds
and writes the consumed prefix with minimal signed widths.
See the [mixed-width histories](../../properties/dependent_width.py).
Random generation and shrink ranks retain their previous limits.

The inverse CDF sampler rounds the fractional part returned by
`math.modf` away from zero on ties. Adding 0.5 to an odd integer in
[2^52, 2^53) can round the intermediate sum up to the next even integer.
See the [signed rounding law](../../properties/dependent_round.py).

### Large divisors

The worker uses [decimal long division](projection.lua) for positive
tagged divisors on scalar, affine and dependent values. Dividing zero
leaves no remainder. The list filter reconstructs the
signed total from the low word and its overflow count before comparing
tagged thresholds or divisors. Raw generation still requires machine words.

## Float replay

[floats.lua](floats.lua) implements raw binary64 admission and callback
projection in Lua. It follows [width conversion](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws.rs#L86-L195)
and [overflow redistribution](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/state.rs#L1326-L1338).
The recording codec reads and writes tag 2 directly. The worker preserves
17 significant digits and uses bit tags for negative zero and nonfinite
nodes. Mixed text draws remain open.

## Float generation

Lua retains the 16 category weights and the default probability drawn
with each case. [The sampler](floats.lua) follows
[libhegel’s category order](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/state.rs#L1271-L1320)
and [magnitude and fraction rules](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/state.rs#L3784-L4081).
The implementation also follows the [Python port](../python/hegel/floats.py)
for the endpoint pool and simplest fraction. All sampling, projection
and encoding run in Lua. The scalar reducer below uses the same choice representation.

## Shrinking a scalar float

[The reducer](float_shrink.lua) implements the lexicographic magnitude
rank and sign ordering of [float_index.rs](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/float_index.rs#L5-L100).
It follows the [finite float passes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/floats.rs#L82-L329)
and [neighbor probes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/mutation.rs#L46-L98).
The cache uses binary64 bits even for a binary32 callback.
Scope is a stable single draw with finite failing magnitude below 2⁵³.

The [float tuple replay checks](../../properties/README.md#float-tuple-replay-repairs) exercise numeric and Boolean
leaves, including reached and skipped NaNs. The protocol compares the decoded callback word. The mutation checks exercise unordered values, integer precision and proper prefixes.

[Scalar and singleton replay](../../properties/README.md#scalar-and-singleton-repairs) checks endpoint precision
and numeric windows at finite maxima. The worker compares integral floats beyond the signed range as exact decimal digits. Rounding a tagged threshold to a double and removing bound validation both break live checks.

## Float span copies

The proposal filter now checks the minimum nonzero magnitude and nonfinite permissions. Removing the magnitude check changes the first raw word at callback 11.
[Both seeds](../../properties/README.md#raw-float-span-copies) matched all 216 steps per path. The probes cover generation and replay only.

[Mixed tuple order](../../properties/README.md#mixed-tuple-order-f533)
uses the same comparison for a tagged integer on either side of a
floating endpoint. [The worker](protocol.lua) reverses the operands and
negates the order when the wide integer comes first. No conversion of
the integer to binary64 is needed. These cases cover supplied replay.
