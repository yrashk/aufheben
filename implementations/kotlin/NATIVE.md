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

The public runner and worker share the Kotlin schedule. It follows the
[pinned copy loop](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3613-L3708)
and uses the [Lua port](../lua/hegel.lua) as a model for span labels.
Proposals may draw a fresh suffix. Replay requires all consumed choices.

The Kotlin short recording encoder translates the algorithm in the
[Java port](../java/src/main/java/dev/hegel/ShortDeflate.java) for payloads
up to 8192 bytes. It follows miniz_oxide 0.8.9, including the order of
equal-weight Huffman nodes. See [LICENSE.miniz](LICENSE.miniz). No Java
port classes are linked. Larger recordings use the JVM compressor.

The list combinator uses a [byte threshold](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1392-L1409)
for optional continuation. Required elements and the maximum length
force decisions without sampling. As in the [Lua model](../lua/hegel.lua),
fixed lengths omit those decisions entirely. The public combinator and
the worker share the Kotlin sequence loop and choice tape.

The Kotlin scalar search translates this repository's
[Java integer passes](../java/src/main/java/dev/hegel/IntegerShrink.java)
for a single raw Long or BigInteger choice. It uses BigInteger for distance, rank and
intermediate arithmetic. Both the public runner and worker call this
Kotlin code. See the pinned [distance passes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L164-L300).
The worker additionally tracks acceptance, filtering and confirmation calls.

The list search in Aufheben.kt translates this repository's
[Java list passes](../java/src/main/java/dev/hegel/ListShrink.java).
The Kotlin implementation shares its distance search with the scalar
reducer and uses the generation stream for continuation probes.
A shrink attempt has a strict prefix budget. The
[pinned runner](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3345-L3374)
distinguishes bounded prefixes from probes allowed to extend. Blob replay
may supply a forced terminal marker when the recording ends.

## Signed pair histories

Aufheben.kt shares the scalar magnitude order and uses BigInteger for transfers.
For fixed pairs with equal bounds spanning zero, check interrupted
deletions, sign changes, redistribution and zero probes after either
coordinate changes. Variable lengths remain outside this evidence.

See the [pinned integer passes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L357-L465)
and the [signed pair law](../../properties/signed_pair_history.py).

For signed lists of length two, a [successful sign change](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L91-L101)
can immediately lower both distances. After bisection stabilizes, the
[individual inspection](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/deletion.rs#L161-L211)
records the trial one step closer to zero without adopting it.

## Copied values outside a destination interval

[Trial.primitive](Aufheben.kt) follows the [pinned proposal repair](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3543-L3553).
For a misfit with no realized source node, choose the first neighbor
of zero clamped to the destination interval. A singleton has no
neighbor and keeps its only value. Strict recording replay still
rejects an incompatible choice.

For [forced product replay](../../properties/forced_product.py), Trial
records the Boolean fixed by its probability without consulting the
saved slot. Later choices retain their original positions. The worker
compares displayed nested tuple values to inclusive bounds in field
order and records the consumed raw values.

## Wide affine products

Kotlin computes affine maps in BigInteger and tags magnitudes from 2^63 in worker output. Raw choices also support BigInteger. See [maintenance](MAINTENANCE.md#wide-affine-products).

For integer distribution windows the sampler splits each positive
logarithm argument into a binary exponent and a mantissa in [1, 2).
This keeps the exponent exact until the final addition. Near 2^47 an
endpoint error can survive inversion as a different integer. JVM math
rounding can still differ from the pinned implementation.

The BigInteger overload follows the [signed 128-bit and arbitrary-size samplers](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1042-L1256)
and the [Python translation](../python/hegel/randomness.py). Bounds select
the sampler. Past either signed endpoint even a narrow interval uses
a magnitude width and individually sampled bytes. Both overloads use
the same Kotlin distribution, signed V1 encoding and scalar reducer.

## Floating-point replay

`Trial.replayFloat` reads a binary64 recording and returns a Double
at the requested width. Failure.draws retains the raw choice. The
engine checks the effective interval before narrowing and uses the
fraction bits for finite overflow. The worker compares the projected
number with integer thresholds exactly. This path supports supplied
tapes only. See the [subset results](../../properties/reports/kotlin-floats.json)
and [maintenance notes](MAINTENANCE.md#floating-point-replay).

## Floating-point generation

`Trial.floating` supports generation and replay at widths 32 and 64.
The Kotlin sampler implements the weighted categories and fallback from
[libhegel 0.53.8](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/state.rs#L1271-L1320)
and follows the same sampling order as this repository's Python and
Lua ports. The Kotlin engine draws fresh category weights for each
trial. Span copying uses the raw binary64 tape, including NaN payloads.
Use `shrink = false` to retain the first
failure. See the [sampling reports](../../properties/README.md#kotlin-float-generation).


## Scalar float shrinking

The Kotlin reducer follows the raw choice ordering and fractional passes
in [Hegel's shrinker](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/floats.rs#L79-L331).
The Python and Lua reducers in this repository informed the Kotlin search.
Kotlin implements the ordering, candidate cache, replay and acceptance
checks in the host engine. Both signed zeros have distinct cache entries.
One finite raw float of magnitude below 2⁵³ is supported. Multiple floats,
large initial magnitudes and nonfinite searches remain outside this reducer.
See [the campaigns](../../properties/README.md#kotlin-scalar-float-shrinking).

[Mixed tuple order](../../properties/README.md#mixed-tuple-order-f533)
uses the JVM's exact `BigDecimal(Double)` conversion in [Worker.kt](Worker.kt)
when an integer field is compared to a floating endpoint. The decimal
spelling of a binary64 endpoint can fall on the other side of a nearby
integer. An equal prefix continues comparison into the next field,
including unordered NaNs. The evidence covers deterministic replay.
