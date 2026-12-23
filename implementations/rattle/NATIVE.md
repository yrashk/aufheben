# Rattle implementation notes

**From scratch.** This new API has no upstream Hegel frontend. [src/lib.rt](src/lib.rt) is the native entry point. It defines totality, range and replay contracts and imports [src/stream.rs](src/stream.rs) through Rattle's built-in Rust dialect.

**Source evidence.** The local stream follows the Hegel sampling algorithms documented by the [Zig](../zig/src/stream.zig) and [Rust](../rust/src/stream.rs) implementations. The package includes the [Hegel MIT notice](LICENSE.hegel). It calls neither implementation. It initializes four SplitMix64 words, advances xoshiro256++ and samples gamma weights for each random example. Tail quantiles use an adaptation of the SunPro exponential algorithm from [libm 0.2.16](LICENSE.libm). No fixture, Python code, Rust engine or foreign library is linked into the sampler.

**Verification status.** The [maintenance guide](MAINTENANCE.md) pins Anthropic's Apache-2.0 research preview, describes the AnTT obligations and records executable-subset checks under rustc. At fadd92d, the native compiler built from source, AnTT discharged the declared contracts, and Bazel checked the linked worker verdict. See the guide for the exact proof scope, trusted base, native tests and independent oracle comparisons. Rust and Python are tools for the separate compatibility checks. Only the optional fresh oracle campaign loads Hegel.

**Worker.** The Rattle Rust-dialect worker contains its own JSON codec,
generator interpreter and mutation history. The span and copy rules follow
the algorithms in [collections.rs](../rust/src/collections.rs) and
[check.rs](../rust/src/bin/check.rs). The worker links the local Rattle library, the Rattle standard library and the pinned upstream Rattle zlib format example. The independent Python comparator
owns the oracle and all expected traces.

**Failure tapes.** The [codec](worker/src/blob.rs) implements a subset of
the wire format described by [the Rust port](../rust/src/blob.rs). The V1 framing and base64 code are local. Compressed inputs use the upstream Rattle decoder. For payloads up to 300 bytes a local DEFLATE encoder follows the miniz
level-six short-block conventions described by the [Odin port](../odin/hegel/short_deflate.odin)
and carries the [miniz notice](LICENSE.miniz). No system zlib or foreign core is linked. [Verifier mode](worker/src/verify.rs) reads corpora
only when explicitly invoked. Test controls exercise incorrect flags,
types, numeric values, ordering, missing records and invalid intervals.

**Shrinking.** The scalar [search](worker/src/shrink.rs) follows the
pass order, cache, sign reflection and interleaved index algorithm described
by [the Rust port](../rust/src/shrink.rs). It uses the Rattle rank and
descent helpers and reevaluates proposals through the same strict draw
path as explicit replay. Neither the oracle nor a second implementation
participates at runtime.


The [counted reducer](worker/src/counted.rs) uses the callback schedule
described in [counted.rs](../rust/src/counted.rs). It evaluates partial
tapes and continuations locally using the same Rattle sampler and verdict.

**Vector reduction.** [vector.rs](worker/src/vector.rs) adapts the MIT
Aufheben Rust port's [pair](../rust/src/shrink/pair.rs), [variable list](../rust/src/shrink/list.rs)
and [magnitude](../rust/src/shrink.rs) pass schedules to Rattle's Rust
dialect. The module uses the Rattle sampler, contract helpers, callback,
cache and wire encoder. It has no runtime or build dependency on another
port. This shared algorithmic lineage limits the independence of comparisons
between those two ports. The external campaigns compare against Hegel.

**Child reductions.** [leaves.rs](worker/src/leaves.rs) adapts the
[Aufheben Rust pass schedule](../rust/src/shrink/clones.rs) to signed
64-bit Rattle values and the checked rank and ordering helpers.
[streams.rs](worker/src/streams.rs) evaluates proposals and closes partial
spans on exhausted choices. The two ports share algorithmic assumptions.
The child serializer and evaluator run entirely inside Rattle.

The [tree module](worker/src/tree.rs) adapts the probability profile from
the [Aufheben Rust tree generator](../rust/src/tree.rs). Rattle records
the raw flags, retries and spans and checks the integer target selection.

The [scalar and binary worker](worker/src/sized.rs) uses Hegel's string
landmarks and adapts the [Rust port's](../rust/src/sized.rs) alphabet
construction. These ports share assumptions about interval boundaries.
Native tests exercise non-BMP replay, invalid scalars, binary length
mismatches and permutation coverage around alphabet sizes 256 and 257.

Float categories and projection adapt [the Rust port](../rust/src/floats.rs).
The Rattle stream retains all 17 category weights, and uses the verified
integer sampler for exponent and mantissa intervals. Native regression
tests check distinct zero signs, subnormal rejection and exact replay of
NaN payloads. They do not establish distributional equivalence.

The IPv4 and IPv6 special-purpose network tables follow Hegel's
`special.rs` via the [Rust port](../rust/src/addresses.rs). The native
worker implements the field draws, masks, UUID rules and presentation
locally. These tables and algorithms are outside the proof boundary.

[Large integer sampling](worker/src/big.rs) follows the decision schedule
in [the Rust implementation](../rust/src/stream.rs), using a local signed
byte vector and Rattle's checked digit operations. The signed 128-bit
path uses the same landmark tables as the 64-bit path. Magnitude
approximation accumulates bytes in binary64 and may round differently
from a single correctly rounded conversion. The empirical checks cover
specific seeds, widths and offsets.

**Wide cloned fields.** The child reducer stores exact signed origins
and reconstructs each trial before rerunning the callback. It supports
one or two integer fields at a leaf or one field in each of two siblings,
with radius at most 2^32 − 1 and leaf depth at most 32. The native
compressed replay test draws siblings in reverse order around ±2^128.
Cache identity, reconstruction and the sequence of proposals rely on
test evidence. The checked rank and ordering contracts apply locally.

The Adler-32 loop invariant follows the fold in Anthropic's
[Rattle format example](https://github.com/anthropics/rattle/tree/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/examples/zlib/format)
(Copyright 2026 Anthropic PBC, Apache-2.0). The local implementation
uses the two running sums from RFC 1950. DEFLATE symbol groups follow
RFC 1951 section 3.2.5, restricted to distances inside the short encoder.
