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

**Scalar replay.** The local decoder accepts a signed integer encoded
as a variable-length integer in two's complement or a legacy
fixed-width signed or unsigned choice that fits `I64`. The worker checks
declared trailing choices and unused child tapes through depth 100.
The decoder bounds both compressed and plain payloads at 4 KiB.
It validates the zlib header, stored and Huffman-coded DEFLATE blocks,
and the Adler-32 trailer. The scalar Base64 codec avoids the 48-lane
vector operations in Clever 0.4.0’s standard encoder, which GCC 14.2
rejects. Reproduction compares the consumed tape after decompression.

**Failure generation.** The reducer ports the [Blood scalar algorithm](../blood/shrink.blood)
to Clever. A nullable Boolean callback distinguishes rejection from pass
and failure. It confirms the initial failure five times, then searches
distances from the closest in-range point to zero. Repeated candidates
reuse the verdict stored in the trace. The next sweep moves successful
passes to the front in stable order. The worker records the original
choice alongside each mapped callback value. Widened arithmetic checks
both endpoints before running a mapped property.

**Output tapes.** The encoder searches the entire integer payload (at
most 18 bytes) for DEFLATE matches, looking ahead one byte. Fixed codes
and an Adler-32 trailer suffice for these short inputs. It keeps the
raw representation on ties. This encoder is specific to one integer.
