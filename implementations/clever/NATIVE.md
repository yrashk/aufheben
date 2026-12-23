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
outgoing trace, the minimum signed integer and values at or above
2⁶³ use decimal tags such as `["integer","18446744073709551615"]`.
This applies to both values and bounds.

**Unsigned draws.** Signed and unsigned samplers use the same
`I128` arithmetic for endpoints, spans and landmark sets. This
keeps 2⁶³ ± 1, 10¹⁹ ± 1 and 2⁶⁴ − 1 in range while constructing
the pool. Each unsigned value has its high bit toggled before
storage in a signed row. This preserves ordering, so the existing
scheduler can compare donor domains and derive a new interval
without rounding either parent. A copied choice outside an
unsigned interval falls back to the lower endpoint.

**Wide integer generation.** The sampler shares the signed 128-bit
distribution and landmark pools with the narrower paths. For nearly
coincident cumulative probabilities, it multiplies a 128-bit random
integer by the inclusive interval size and uses both halves of
the 256-bit product to round the offset. The conversion to binary64
retains a sticky bit for rounding. Values outside the signed 128-bit
range use a local sign and little-endian magnitude implementation.
This path follows the [Python sampler](../python/hegel/randomness.py)
for the endpoint pool, magnitude width and byte-wise rejection loop.
The worker serializes the full decimal value in the choice and bounds.
`Wide.triples` follows the [Blood scheduler](../blood/wide.blood) by
assigning exact signed magnitudes distinct IDs. The existing `Copies`
scheduler compares those IDs for equality. After a copy, the generator
rebuilds the third interval from the actual parent values and replaces
an out-of-range donor with the nearest legal value to zero.

**Scalar replay.** The local decoder accepts a signed integer encoded
as a variable-length integer in two's complement or a legacy
fixed-width signed or unsigned choice. For domains extending outside
`I64`, `Wide.inspect` decodes into a signed byte vector, including
negative powers of two, before comparing the bounds. The worker checks
declared trailing choices and unused child tapes through depth 100.
The decoder bounds both compressed and plain payloads at 32 KiB.
It validates the zlib header, stored and Huffman-coded DEFLATE blocks,
and the Adler-32 trailer. The scalar Base64 codec avoids the 48-lane
vector operations in Clever 0.4.0’s standard encoder, which GCC 14.2
rejects. By default recheck compares the consumed tape after
decompression. Add `--exact-blob` to compare envelope bytes as well.

**Failure generation.** The reducer ports the [Blood scalar algorithm](../blood/shrink.blood)
to Clever. A nullable Boolean callback distinguishes rejection from pass
and failure. It confirms the initial failure five times, then searches
distances from the closest in-range point to zero. Repeated candidates
reuse the verdict stored in the trace. The next sweep moves successful
passes to the front in stable order. The worker records the original
choice alongside each mapped callback value. Widened arithmetic checks
both endpoints before running a mapped property.

For one-sided intervals outside signed 64-bit bounds, `Wide.check`
samples the original domain and translates only the reducer's inputs.
The nearest endpoint becomes +1 or −1, preserving the sign and all
distances from that endpoint. Adding back the origin before each
predicate evaluation preserves parity and residues. The reducer needs
room for adjacent probes, so the span cannot exceed 2⁶³ − 6.

**Output tapes.** The short DEFLATE encoder follows the
[Python implementation](../python/hegel/short_deflate.py) of
miniz_oxide ([license](LICENSE.miniz)). It walks matching three-byte
hashes in reverse order with a bounded search and lazy lookahead.
For 9–47 bytes it uses fixed Huffman codes. For 48–8,192 bytes it builds
dynamic tables. The encoder limits header codes to seven bits and literal
and distance codes to fifteen. Outside the single-block range and on
ties it keeps the raw payload.

**Series generation.** The copy scheduler follows the independent
[V series implementation](../v/hegel/series.v) and the earlier
[Blood worker](../blood/hegel.blood). Clever stores typed rows of
primitive choices. The history set compares full byte keys with eight
bytes per choice, preserving adjacent 64-bit integers. The scheduler
consumes the random label and both indices even for incompatible
domains. It spends at most five proposals per donor. If a copied parent
changes a dependent interval, the third value must still fit or fall
back to the closest admissible integer to zero.

Variable lists reconstruct continuation nodes from the element count.
Forced markers do not consume entropy. Positional sampling removes
indices, then sorts the selected indices for subsequences. Dictionaries
stop when the population is exhausted without adding a stop marker.

**List and counted replay.** The typed reader follows the
[V replay rules](../v/hegel/list_replay.v). Variable integer lists
reconstruct forced continuations and the forced stop from the bounds
(F220). A supplied forced slot consumes any structurally valid record,
including a nested child. The stop at maximum length may be absent.
Optional continuation slots still require Booleans and elements must
be integers in range. The writer emits the reconstructed markers. A counted
suffix uses a count choice instead of markers. The sum of up to
1,024 signed 64-bit elements fits in an `I128`. Decimal thresholds
outside the reachable range retain their sign and order relative
to every possible sum. The decoder validates unused declared records
before the writer emits the consumed prefix.

**Fixed pairs.** Clever specializes the shared child-stream pair
reducer at depth zero using [V's list schedule](../v/hegel/list_shrink.v)
and [SBCL's pair searches](../sbcl/shrink.lisp) as references. Sorting
and the two deletion probes run in separate passes. When sorting
improves the pair, its priority can rise on the next sweep while the
deletions stay in place. A complete cached prefix suppresses a partial
deletion. Otherwise both deletions report the surviving integer and
interrupt before returning a list. Initial inspections and negative
neighbor probes cache verdicts without accepting them. Later adoption
of a cached failure spends one of 500 improvements without repeating
the callback. The final check decodes the serialized pair before
applying the predicate again.

**Count generation and reduction.** The scheduler follows
[the V counted engine](../v/hegel/counted.v). Clever uses its own
`Series` copy logic and `Case` generator. The count is an ordinary integer
choice. A copied count can shorten the callback or require a fresh
suffix. A tighter element range repairs an out-of-range copied value
during generation. Explicit replay still rejects the same invalid tape.

`Series.checkCount` passes the count to a nullable predicate and records
every choice, including rejected counts and truncated shrink attempts.
The reducer tracks duplicate groups, lowered counts and suffix probes.
A coarse proposal can lower the counterexample while its observed
acceptance flag remains false. The generated count must be between zero
and 1,024. For a positive minimum, only maxima through ten are covered.

**Text and binary choices.** Clever follows the sampling order in
[Aufheben's V implementation](../v/hegel/sized.v). The ordered
`GLOBAL_CONSTANTS_STRINGS` pool comes from Hegel via
[V's constants](../v/hegel/constants.v) under [MIT](LICENSE.hegel).
Clever sorts the endpoints of inclusion and exclusion ranges and merges
adjacent spans. It counts Unicode scalar values, omits surrogates and
encodes each scalar as a little-endian 32-bit integer on the tape.
Binary choices carry raw octets. The two tags cannot be interchanged.

**Child streams.** The native `Plan` follows the [V branch engine](../v/hegel/branches.v).
A clone draws four words from its parent and inherits the distribution
weights. Direct root draws can be copied after ten valid callbacks.
Nested draws carry both generator and primitive spans. The tape stores
each child at its creation point. Reading each leaf back into its original
draw slot restores callback order even when parents and children alternate.
Unused records are validated before the replay result is serialized.

Single-integer chains reuse the local scalar reducer. Failed attempts to
delete a required child leave interrupted callbacks in the trace. The
reducer skips those entries when consulting cached scalar verdicts.
For two integers the reducer follows [V's paired passes](../v/hegel/branch_pair.v)
and [sibling scheduling](../v/hegel/branch_two.v). Coordinates measure
distance from the closest legal value to zero. The original arbitrary-size
values are reconstructed for each callback. A pair in the same child can
transfer part of the first choice to the second and compare both ranks
lexicographically. Siblings shrink in creation order. The verdict cache
filters on the untouched sibling before each scalar sweep. Interrupted
deletions preserve partial draws and both spans at an exhausted leaf.

Each domain can span at most 2⁶⁰. Two draws in one child need equal
domains or two zero-based nonnegative domains. Shrinking deeper sibling
trees, Boolean leaves and three or more child draws remains open.

**Recursive binary trees.** Clever follows [the Python profile](../python/hegel/recursion.py)
and [Nim's binary specialization](../nim/src/hegel/tree.nim). Each
completed fork has two children. The branch probability uses that fixed
arity, the effective target and the retry count. The root draw keeps a
single stream across retries. A leaf overflow retries before emitting a
finish choice, whereas an underfilled tree can request a retry at the
finish marker. After two such requests the next finish is forced.

The native scheduler records spans for trees, pairs, leaf generators,
integer primitives and Boolean primitives. It groups spans in opening
order, including those abandoned on retry. Mutation copies compatible
spans and rejects already visited tapes using keys that distinguish
Booleans from integers. Replay validates every ordinary choice and
reconstructs forced branch and finish decisions independently of stale
tape values. The writer serializes the consumed records.

**Structured generators.** Following [V's composition engine](../v/hegel/composition.v),
Clever builds a postorder table with generator labels derived from child
labels. A copied interval can therefore reach a sibling with different
bounds or coefficients. The destination interprets the raw choices.
The scheduler groups distinct intervals by label and orders ties by end
position. Variable-length containers record a continuation decision for
each attempt, including forced starts and stops. A rejected duplicate
retains its choices. Once rejections exceed both three and twice the
current size, the draw stops or interrupts if the minimum is unmet.

For structured inputs the worker reads both protected numeric tokens and
original JSON types. The protected tokens supply exact decimal digits,
and the original types distinguish strings from numbers. The standalone
verifier checks both views of supported structured traces.

**Variable-length integer lists.** Clever follows the adaptive passes in
[V's list reducer](../v/hegel/list_shrink.v). The search records complete
and interrupted attempts on alternating Boolean and integer tapes. A
deletion can shift an integer into a marker slot. The interpreter applies
the minimum length before deciding whether that marker terminates the
list. Repeated-window cuts compare marker constraints as well as values.
A longer observed tape suppresses redundant interrupted prefixes.

The scheduler prioritizes passes that shorten the list, then those that
lower it lexicographically. Grouped duplicate reductions, individual
integer simplification, offsets and redistribution operate on the current
best list. A fresh boundary probe advances the root stream by four words.
A continuation can draw up to eight new integers before an open marker
interrupts the callback. The final predicate runs on the decoded tape.

## IP addresses and UUIDs

The [address generators](worker.clvr) reuse the native integer sampler
for every field. Special-use network order follows Hegel’s
`special.rs` ([license](LICENSE.hegel)). For an explicit IPv4 network
the single field spans the absolute network and broadcast addresses.
A special-use address instead draws a network index and a host offset.
The largest offset range has 121 bits, so the sampler uses signed
128-bit arithmetic and adds the result to an unsigned 128-bit base.

A raw UUID consumes two unsigned 64-bit words. Version and variant
bits change only in the formatted value. For example, two zero words
give `00000000000040008000000000000000` for version 4. With no fixed
version they give 1. The optional nil decision precedes both words and
skips them when it succeeds.

An ordinary tuple of two words can share the same initial choices yet
diverge after ten passing callbacks. The tuple scheduler recognizes
repeated integer spans and may copy one word over the other. The
address generators draw a fresh case each time. Structured integer
children reuse the unsigned ordinal representation. Copy validation
and duplicate detection compare the actual numeric values, preserving
the difference between −1 and 18,446,744,073,709,551,615.

## Floating-point generation and replay

The [sampler](worker.clvr) follows the [V implementation](../v/hegel/floats.v)
and the category order in the Rust oracle. Each case keeps the 17 gamma
weights already consumed by the stream. An unavailable category falls
back to exponent sampling or linear interpolation. Discrete pools
deduplicate by bits, so both signs of zero can appear.

Binary32 affects the endpoint neighbors, special constants and public
projection. The choice node and the tag 2 tape retain all 64 original
bits. A finite binary64 choice that overflows binary32 uses its fraction
bits to pick a position between the clipped bounds. Nonfinite choices
keep their original payloads. Replay checks the original choice against
the current interval before applying the projection.

The worker turns an open bound into the adjacent included number at the
requested width. It derives the subnormal policy after that adjustment.
The binary64 endpoint sampler can step from negative to positive zero,
whereas an open lower bound of either sign of zero starts at the
smallest positive subnormal.

**NaN payload regression.** At seed 2 and budget 32, callback 14 draws
the word `7fff257d70174927`. Passing it through a Clever floating-point
value produced the canonical NaN `7ff8000000000000`. The sampler now
assembles the sign, exponent and payload in a `U64` and writes that
word directly. The `floatBoundaries` law checks this case.

### Replay by total

The `counted-sum` replay path reuses the counted reader. Divisibility and
both failure bounds apply to the consumed readings’ sum. The leading
count and unused suffix contribute nothing. With `shrink: false`,
generation stops at the first failure. `Series.checkPacket` passes the total to the predicate and skips length reduction.
With `shrink: true` and `fail_at: 0`, the counted reducer can reach an
empty packet. Complete probes use the sum, interrupted probes retain
their partial tape. A positive threshold of one
also works when the first failing packet starts with a positive reading.
This subset uses maxima through ten without filtering. After retaining
one reading, the reducer can lower it to one. A first reading of zero
and thresholds above one remain open.
