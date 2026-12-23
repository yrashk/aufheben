# Zig implementation notes

**From scratch.** This frontend introduces a new Zig API. It uses Zig's standard library for JSON, base64, decompression and arithmetic. No other engine or language runtime is loaded.

**Native entry point.** [src/hegel.zig](src/hegel.zig) exposes `check`, `replay`, `replayEvent` and `replayBlob`. The [JSON-lines adapter](src/worker.zig) records the callback stream and can also compare frozen runs offline. Only verifier mode opens a fixture directory.

**Source evidence.** There is no earlier Zig frontend in the pinned upstream inventory. The [sampler](src/stream.zig) and [reducer](src/shrink.zig) implement the algorithms used in Hegel and the project's native Python and Elixir engines. See [Hegel attribution](LICENSE.hegel). The positive-tail exponential follows [SunPro](LICENSE.expm1). The [tape writer](src/tape.zig) handles integer and Boolean sequences with fixed and dynamic Huffman codes. Match selection follows [miniz_oxide](LICENSE.miniz). The dynamic header follows the [SBCL encoder](../sbcl/deflate.lisp).

**Scope.** Scalar reduction extends to fixed integer pairs with a sum threshold. The [Rust port](../rust/src/shrink/pair.rs) served as the algorithm reference for the Zig pair reducer. Passing flat tuples and dependent programs exercise generation and mutation. The [maintenance guide](MAINTENANCE.md) lists the checked surface and open work.

## Bounded sequence generation

The Zig stream samples continuations from the low byte of a random word.
The worker interleaves those choices with element nodes. List length is
part of the native mutation cache key. Lists and tuples share the 64-slot
event buffer. Failure blobs support flat tuples and lists. General list shrinking remains open.

Position sampling follows the pinned Python generator's
`_draw_index_sample` in `hegel/generators/collections.py`. Zig keeps a
bounded array of remaining indices. The filter mutation rule follows
`libhegel/src/native/test_runner.rs` in the reference source. Both
algorithms run entirely in [the Zig runner](src/hegel.zig).

## Structural generators

[composite.zig](src/composite.zig) implements nested tuples, branches,
sequences and distinct integer collections in Zig. Its span grouping and
prefix repair follow the [native Python engine](../python/hegel/engine.py).
Empty generators at different positions contribute separate spans to the
mutation schedule. Generated mutations repair stale choices. Explicit
collection replay checks types, bounds and forced continuations. The JSON adapter
normalizes sets after generation and preserves the original choice order.

The binary tree generator follows the retry and span schedule in the
[native Swift](../swift/Sources/Aufheben/Engine.swift) and
[OCaml](../ocaml/hegel.ml) implementations. Zig handles every attempt
locally. On replay, forced tree decisions occupy a slot and produce false
even when its type is wrong. The forced stop after the third completed
attempt can be omitted. Earlier ordinary retry markers are required.

## Variable list reduction

The [native list reducer](src/list_shrink.zig) follows the search order
of the [TypeScript reducer](../typescript/src/list-shrink.ts). Zig reuses
its scalar simplifier and stores the active length alongside each value
array. The reducer tries shorter spans, shared values and coordinated
changes, then probes longer continuations with a child stream.
The native observer distinguishes a missing element from a missing
continuation. The worker serializes the consumed prefix in both cases.

Repeat cuts follow `delete_between_repeats` in
`libhegel/src/native/shrinker/deletion.rs` at version 0.53.8. For each
window of one to four choices, Zig finds its next occurrence of the
same types and values. Marker positions must also agree on forced
status. A fixed bit set deduplicates candidate endpoints before the
reducer tries them in descending order. Different cuts may still produce
identical interrupted callbacks.

The [counted reducer](src/counted.zig) ports the search order of
[Aufheben Go](../go/counted.go) to Zig. It keeps complete and partial
tapes distinct, deduplicates probes by length and contents, and uses a
child stream for each continuation. Generated suffix repair follows
[Aufheben Racket](../racket/engine.rkt). Neither port is invoked at runtime.

Variable lists use stable pass ordering from libhegel 0.53.8
(`libhegel/src/native/shrinker/scheduling.rs`). The reducer compares
the list length and number of accepted changes before and after each
pass. It runs deletion successes first on the next sweep, followed by
value improvements and then idle passes. Ties keep their previous
order. Moving value between elements has its own priority, independent
of attempts to lower both. The [native test](src/hegel.zig) checks six
successive probes after an accepted deletion.

## Wide integers

[The Zig sampler](src/stream.zig) follows the large-integer distribution in
[the native Python engine](../python/hegel/randomness.py), including the
order of endpoint and power-of-two candidates and byte rejection after
drawing a bit width. [The scalar runner](src/wide.zig) keeps the property,
replay and observer at i1096 precision. For one-sided windows it translates
the bounds and candidate together so that the [existing reducer](src/shrink.zig)
can compare distances from the simplest in-range integer. The tape writer
stores the shortest signed little-endian representation and shares its
compressor with the standard runner.

## IP addresses and UUIDs

The [network tables](src/networks.zig) follow Hegel's MIT-licensed
special.rs, with [license retained](LICENSE.hegel). The native
[composite runner](src/composite.zig) records choices for components
without giving each one a separate mutation span. Its F178 regression
checks the eleventh address after the first ten successes.

The local sized iterator uses the native child stream, counts Unicode
scalars and stores disjoint intervals for character filters. The ordered
edge string pool follows Hegel GLOBAL_CONSTANTS_STRINGS under
[MIT](LICENSE.hegel). The worker encodes each byte draw in base64 and
reports a single choice per nonempty domain. Standalone replay validates
the tape tag, length, UTF-32LE scalars and domain before returning
the draw. An empty alphabet consumes no record. General shrinking
of byte strings and text remains open.

The [floating-point generator](src/floats.zig) implements Hegel's
17 weighted categories and binary32 projection in Zig under the same
[MIT attribution](LICENSE.hegel). The native stream retains the category
weights from initialization. The tape stores the unprojected binary64
choice including NaN payloads and signed zero. Coverage is limited to
standalone float generation and replay. Mixed float programs and
general float shrinking remain open.

## Cloned streams

[Plans and replay](src/branches.zig) separate stream creation order,
callback order and the child records nested inside each tape. The
[reducer](src/branch_shrink.zig) uses the Zig scalar magnitude search
on relative coordinates. Its scheduling, interrupted deletions,
joint transfers and traversal follow the project's [native V
port](../v/hegel/branches.v). The Zig worker serializes interrupted
spans, including zero-width spans at exhausted children.

The [single-block writer](src/tape.zig) follows the bounded hash-chain
and lookahead algorithm used by [native Python](../python/hegel/short_deflate.py)
and miniz_oxide (see [license](LICENSE.miniz)). The 8,192-byte cutoff
covers the tested pairs of wide integers and signed list recordings. Longer bodies use the raw
envelope and can differ from the reference's compressed bytes.

## Signed list replay

The signed list campaign exposed two independent limits. Seed 713414 yielded the first example. The original list of 64
signed readings fits the old 66-slot buffer. Its compressed header,
however, needs an eight-bit code before limiting. A reduced example
with 31 readings checks the exact seven-bit redistribution in
[the tape tests](src/tape.zig).

Longer generated lists exposed a separate size check. The
[runner tests](src/hegel.zig) replay every fixed length from zero to 96
with alternating 32-bit endpoints and a final out-of-range reading
that must stay unread. Each length is replayed against a failing and a
passing threshold. The other generators keep their previous limits.

In F262, the JSON worker and the reader both checked a variable-length
list against the 66 slots used by the reducer. Blob replay now checks
the 128 slots available in the event. A separate regression reads 128
alternating signed endpoints, then lowers the maximum to 127. This
forces an earlier stop and changes the encoded body from 1,542 bytes
to 1,530. The [writer test](src/tape.zig) also checks a 4,050-byte
backwards reference near the new compression limit.

## Copy candidates in weighted tuples

A tuple with a forced false followed by a nested pair of fair flags
is enough to expose the grouping rule. Run seed zero with budget 11.
At callback 11 the original composite sampler drew
`[false, [true, false]]`. The reference drew
`[false, [false, false]]`.

The two Boolean constructors share the same generator label.
Separating them changes the spans available for copying and the
resulting random cursor, even when no new copy reaches the callback.
The [composite generator](src/composite.zig) compares tuple shapes
using that shared label. When selecting a donor it still requires
matching probability constraints.

### Replay a total

Set `.kind = .counted` and `.sum_readings = true` on a
[`Program`](src/hegel.zig) passed to `replayEvent`.
The predicate adds `draws[1..]` in an `i256` accumulator and
checks divisibility before the failure interval. `zig build test`
exercises rejection and the failure boundary.
The [`counted-sum` example](MAINTENANCE.md#which-readings-enter-the-total)
shows how to change the predicate on a saved packet.

### Generate packet totals

Set `.sum_readings = true` and `.shrink_counted = false` on a
[`Program`](src/hegel.zig) of kind `.counted`. After four unreported
checks the runner invokes the property one last time on the original
choices. `zig build test` compares shared and independent limits.

For `shrink: false`, use a nonnegative `fail_at`, `lo = 0`,
`hi` from 1 through 10 and a budget from 1 through 24. Optional
`multiple_of` filters totals before testing the inclusive failure window.

With `shrink: true` and `fail_at = 0`, the empty packet always fails. After five confirmations, the counted reducer
checks each complete proposal against the sum and reports interrupted
proposals before filtering. The maximum count may reach 65 for budgets
above one. A single random case supports maxima through 10.

### Keep one unit

[The counted reducer](src/counted.zig) also supports
`fail_at = 1` when `hi` is 1 through 10, no filter excludes one and
the first failing packet starts with a positive reading. When that
reading exceeds one, the reducer tries it twice as a count without
drawing a suffix, unless it equals the initial count. It then accepts
`[1,1]` and sweeps twice, skipping cached singletons. A leading one
needs only one sweep. Other positive minima remain unsupported.
