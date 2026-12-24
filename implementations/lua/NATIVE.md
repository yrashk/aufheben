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
in [projection.lua](projection.lua). The input choice remains a Lua
integer. Coefficients and results can use the tagged wire format.
The narrow sampler draws from a sorted union of the two landmark
sets. Wider intervals keep the two categories separate. See
[maintenance](MAINTENANCE.md#wide-projections-and-overlapping-integer-pools).
