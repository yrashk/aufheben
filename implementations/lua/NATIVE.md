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
