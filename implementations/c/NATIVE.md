# C implementation notes

**From scratch.** [hegel.h](hegel.h) and [hegel.c](hegel.c) implement a
C callback interface. The generator follows the seeded algorithms in
Aufheben's [Ada port](../ada/hegel.adb) and the pinned Hegel engine.
[MIT notice](LICENSE.hegel). The upstream C ABI exposes the Rust engine
and supplies no runtime code here. The library links system libm and
zlib. The [worker](worker.c) and [verifier](verify.c) need json-c. No runtime worker or
fixture lookup participates in a property.

A context pointer stays caller-owned. Cases and choice records use stack
storage. The returned result contains the recording by value. The
callback may run repeatedly during reduction and confirmation. Keep its
verdict independent of earlier invocations.

Use `return ah_reject(tc)` to discard a case. The caller can inspect
`result.cases - result.rejected` after `ah_check_filtered`. The result
structure changed to hold both 64-bit counters. Rebuild existing callers.

The [single integer reducer](scalar.inc) implements the pass order of
Aufheben's [independent Python model](../python/hegel/shrink.py) in C.
Its temporary cache uses heap storage and is released after each failure.
The [internal observer](internal.h) exposes callback phases to the worker.

[Integer lists](list.inc) follow the pinned length and continuation rules.
Repeated element copies follow the [Lua generation loop](../lua/hegel.lua).
The cache for a single list uses heap storage until the search returns.
The [short recording writer](short_deflate.inc) implements the match order
and code lengths of the [C++ model](../cpp/include/hegel/short_deflate.h)
in C. See the [miniz notice](LICENSE.miniz). Only zlib checksum and
inflation routines are needed from the system library.

The list marker allowance adds 65 Boolean slots to the 64 ordinary
choices. The default result buffer holds 2740 base64 characters and a
terminator for the largest raw recording. Rebuild C callers because
the size of `ah_result` has changed.

The copy pass in [list.inc](list.inc) also handles plain sequences of
bounded integer draws. Only matching constraints can donate a value.
The case distinguishes generated proposals from strict replay. A changed
interval can repair a proposal while the same recorded choice is invalid.
This implements the single-draw spans of the pinned
[mutation loop](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3613-L3680).

The unsigned scalar and list calls share the C sampler, tape and cache
with signed draws. Internal storage of at least 128 signed bits preserves the order of
all 64-bit choices. Positive values above INT64_MAX use a zero sign byte.
The [pinned integer sampler](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1042-L1102)
selects between endpoint, curated, diffuse and distribution draws.

The 128-bit sampler multiplies two unsigned 128-bit operands using
four partial products. The inverse distribution uses the SunPro
polynomial from the [C++ port](../cpp/include/hegel/integers.h) translated
into C. See [the permission notice](LICENSE.expm1). The V1 writer uses
minimal signed bytes through 24 bytes per integer. Rebuild all C callers
for the enlarged result structure.

On targets with 192-bit C bit-precise integers, [big.inc](big.inc)
implements the [pinned large-integer sampler](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1104-L1256).
The bounds select the sampler for each draw, including a dependent draw
back inside signed 128 bits. The bit width comes from the distribution
around the clamped target. Masked random bytes fill the remaining bits.
Compilers without this extension retain the 128-bit path. All builds
reserve space for 64 integer records of 30 bytes each, 65 two-byte markers
and five bytes of framing before base64 encoding.

[Fixed pair reduction](pair.inc) follows this repository's
[Java pass order](../java/src/main/java/dev/hegel/ListShrink.java) and
reuses the C scalar minimizer for individual coordinates. The engine
caches complete attempts, reprioritizes successful passes and probes
[redistribution and simultaneous decreases](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L357-L465).
It stops adopting after 500 improvements. No other runtime participates.

For signed pairs spanning zero, the pass order also follows
[Lua's signed list reducer](../lua/list_shrink.lua). The scalar and pair
reducers share the bounded sign index. A successful sign flip can lower
the [common offset](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L697-L755)
immediately. A [stalled inspection](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/deletion.rs#L161-L211)
can cache a callback without adopting it. Signed 128-bit intermediates
hold the complete product of two signed 64-bit coordinates and the
exact sum during redistribution.

## Copying fixed products

The [worker](tuple.inc) compiles nested products to preorder spans.
The [native scheduler](product.inc) groups by generator shape, follows
the [pinned span selection](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3613-L3707)
and shares the list engine's execution cache. A proposal compares
the leading constraints before choosing a direction. It copies raw
values, checks for a duplicate, and consumes a child stream only
for a new proposal. The receiving property restores forced flags
and repairs incompatible interior integers before applying maps.
The implementation follows the native COBOL scheduler in
[tuple-copy.cpy](../cobol/tuple-copy.cpy) and runs entirely in C.

## Forced tuple replay

The [tuple adapter](tuple.inc) runs the same draws through ah_replay.
It compares nested fields in display order and uses length to break
a prefix tie. The [engine](hegel.c) handles forced probabilities before
reading a saved value, following the pinned
[Boolean path](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3420-L3445).
The recorder emits only the resulting choices in draw order.

Tuple maps use [signed decimal arithmetic](projection.inc) in the C
worker. Each coefficient can have up to 512 decimal digits plus a sign.
The default raw sampler uses the compiler’s 128 or 192 bit path. Scalar
maps and public callbacks retain their existing limits.

The scalar worker uses the [tuple decimal arithmetic](projection.inc)
with scratch space sized from the coefficient strings. It computes
residues a digit at a time and compares signed decimal window endpoints.
Only the raw draw enters the tape. The default sampler uses signed 192-bit
integers where supported and 128 bits otherwise. Larger scalar divisors
use decimal long division in the same scratch space after projection.
A list contains at most 64 machine integers. If a positive divisor
exceeds the compiled signed width, only a zero sum can pass.

## Extended integer build

On targets with `__BITINT_MAXWIDTH__ >= 1088`, define `AH_EXTENDED` for
the entire program to enable `ah_i1088` and `ah_int1088` with the same
inclusive bounds as `ah_int192`. Check `AH_HAS_INT1088` after including
hegel.h. The Makefile enables this mode for the JSON worker and extended
tests. The ordinary build retains its original API and result layout.
**Recompile every translation unit with the same setting.** The extended
`ah_result` stores up to 12,300 base64 characters plus the terminator.
The extended engine uses larger stack frames for cases and compression.

The extended width covers both signs of 2¹⁰²⁴ with headroom for a
translated interval. [The sampler](big.inc) caps the distribution input
at the largest finite binary64 value and retains the integer bound for
sampling bytes. Shrinking still needs a rankable interval. One-sided
intervals of span through 2⁶⁴−1 qualify at any supported origin.
An integer predicate outside the raw range uses the worker's decimal
identity projection, so replay can test a threshold beyond the maximum.
Integers beyond the signed raw width still require another representation.

The worker's dependent replay uses [integer prefixes](hegel.c) and
[decimal comparisons](dependent.inc). It validates the entire V1 tape,
including unused choices, and emits a canonical recording of the three
consumed signed values. This path can handle wider bounds and choices
than the callback API. The limit of 129 top-level choices and
the compiled tape size bound still apply. Dependent replay accepts positive
decimal divisors beyond the sampler width through the same long division
as scalar projection. This does not extend
generation or dependent failure search.

## Scalar and tuple float replay

[float.inc](float.inc) reads typed binary64 choices through the native
engine. It checks the raw domain, projects finite values at the requested
width and preserves the original bits in the tape. Comparisons stop at
the first unequal field. Reaching NaN makes the ordered predicate false.
Integer comparisons split out any fractional remainder before comparing
the integral part in the worker's wide type.

Scalar and tuple fields share the same worker path. Exclusive bounds
advance by one value at the requested width. Following pinned Hegel
[draws.rs](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws.rs#L169-L193),
finite magnitudes above FLT_MAX round to the endpoint until the overflow
midpoint. From there the low 52 bits select a fraction of the finite
interval. Multiplication and addition round separately before clamping.

## Float generation

The public ah_float callback and worker share [the sampler](float_sample.inc).
It implements the category selection in pinned
[state.rs](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1271-L1320)
and the width-specific samplers at lines 3624–4085. The independent
C implementation also follows the algorithm in Aufheben's
[Python sampler](../python/hegel/floats.py). No Python runtime is used.
The worker can copy matching spans using their raw choices. Different
float widths prevent a leading-field copy.

Public bounds are inclusive. Use infinite endpoints for unbounded sides.
The worker rejects explicit nonfinite JSON endpoints and exclusive bounds
that advance into infinity. Public callbacks lack product span metadata,
so repeated fields can differ from a structured tuple after ten cases.

## Scalar float reduction

[float_shrink.inc](float_shrink.inc) implements the scalar subset of
[Hegel's float passes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/floats.rs#L79-L331)
in C, following the local [Python model](../python/hegel/float_shrink.py).
The reducer orders magnitudes by integer simplicity and reversed
fractional bits, then interleaves signs. It caches raw words, replays
each trial through the property and confirms the final tape. The
500-improvement limit counts accepted changes even when rounding
preserves the callback value.

The reducer handles one finite raw float below 2⁵³ in magnitude.
Other float failures retain the first recording. The worker supports
scalar failure windows with finite endpoints below that magnitude.
Stall timing, multiple floats, nonfinite choices and larger magnitudes
remain open.
