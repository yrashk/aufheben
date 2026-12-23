# Clever implementation notes

**From scratch.** The local [worker and sampler](worker.clvr) use
[CleverLang 0.4.0](https://github.com/cleverlang/cleverlang/releases/tag/v0.4.0).
There is no upstream Clever Hegel binding. Clever compiles its own
standard library and the implementation to a native executable via C.
The system math library supplies the square root. The executable
requires neither libhegel nor a second implementation.

**Origin.** The sampler follows Aufheben's [Blood stream](../blood/hegel.blood)
and [V stream](../v/hegel/stream.v), including the Hegel integer
distribution. See [LICENSE.hegel](LICENSE.hegel) and
[LICENSE.expm1](LICENSE.expm1) for the SunPro positive-tail reduction.
Clever uses explicit wrapping arithmetic for the random stream and
checked arithmetic in the rest of the sampler. Its typed `law` tests
the stream independently of the JSON worker.

**Protocol.** Clever’s dynamic JSON parser converts numeric tokens
to binary64. The worker quotes number tokens before parsing and reads
integer bounds and seeds directly from the decimal digits. In the
outgoing trace, the minimum signed integer uses the tagged
`["integer","-9223372036854775808"]` representation.
