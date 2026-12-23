# Lua implementation notes

**From scratch.** The public interface in [hegel.lua](hegel.lua) uses
Lua callbacks and methods on a case. It introduces a new API.

The Lua engine implements SplitMix64 seeding, xoshiro256++, per-case
sampling and V1 recordings in the host language. The [inflater](inflate.lua)
reads zlib streams. New recordings use the raw envelope.
[stream.lua](stream.lua) follows the sampling rules in the
[Julia implementation](../julia/src/stream.jl). The positive tail calculation includes the [SunPro notice](LICENSE.expm1). The wire format follows
[the reference protocol](../../fixtures/README.md). See the
[Hegel license](LICENSE.hegel). There is no runtime dependency on another
port or on libhegel.

[Maintenance notes](MAINTENANCE.md) give commands, evidence and limits.
