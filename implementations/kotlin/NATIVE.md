# Kotlin implementation notes

**From scratch.** [Aufheben.kt](Aufheben.kt) defines the Kotlin/JVM
API and engine. This implementation introduces a new frontend. It does
not load another port, a reference library or stored examples.

The sampler follows the SplitMix64, xoshiro256++ and distribution
algorithms used by libhegel 0.53.8. The [Julia sampler](../julia/src/stream.jl)
and [wire format](../julia/src/wire.jl) informed the Kotlin implementation.
See [the upstream notice](LICENSE.hegel). The JVM supplies arithmetic,
Base64 and zlib. Gson belongs only to the JSON-lines adapter.

See [maintenance notes](MAINTENANCE.md) for scope and commands.
