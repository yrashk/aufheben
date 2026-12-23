# Odin implementation notes


**Native adaptation.** This frontend retains code from [deepankarsharma/hegel-odin at `19fa8710`](https://github.com/deepankarsharma/hegel-odin/tree/19fa871022c614961d6f68794f0a13675f6a5086) and uses a native engine.

Adapted generators, runner and test case APIs now use an Odin engine. System math and zlib remain.

**Source evidence.** The original test helper is unchanged. The generator tests retain selected bodies and the adapted public files carry notices. See the [license](LICENSE) and [engine notice](LICENSE.hegel).

**Native entry point.** [`hegel/engine.odin`](hegel/engine.odin) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/071e570c808c1c56a2111721dd7913100527190d).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/odin.json).

**Scope.** Full test parity and multiple failures remain open.

## Collections and mutation

[collections.odin](hegel/collections.odin) retains the five typed factories
from the [pinned source](https://github.com/deepankarsharma/hegel-odin/blob/19fa871022c614961d6f68794f0a13675f6a5086/hegel/collections.odin).
The collection handle now points to per-case Odin state. Native draws
record continuation choices, rejection counts and forced decisions.
The list-size test retains its upstream body. The uniqueness test uses
integer map keys because the text generator is still missing.

[test_case.odin](hegel/test_case.odin) records span positions for the
mutation engine. [pair.odin](hegel/pair.odin) uses the existing Odin
scalar simplifier and follows the [Zig pair algorithm](../zig/src/shrink.zig).
[list_shrink.odin](hegel/list_shrink.odin) implements the variable-length
sum passes in Odin following the [TypeScript reducer](../typescript/src/list-shrink.ts).
It uses the same native scalar simplifier, case runner and choice stream as
the rest of this package. After each sweep the reducer prioritizes passes
that shortened the list, then passes that improved values, then idle
passes. Ties keep their previous order. Transferring values between
positions and lowering them together run as separate passes.
The [checker](check/collections.odin) composes the native primitives for
nested programs and sampling by position. No foreign engine runs these draws.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py odin --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

## Binary trees

The [Odin sampler](hegel/tree.odin) adds a typed binary tree generator
to the adapted API. It follows the probability schedule in the
[OCaml engine](../ocaml/hegel.ml) using Odin's own stream, span recorder
and replay tape. The [worker](check/collections.odin) converts integer
leaves to wire values within the leaf span so that serialization
doesn't add a new mutation group. The [native tests](tests/native_test.odin)
exercise F166, F168 and F169 directly through the public API.

## Signed integers beyond i128

[big.odin](hegel/big.odin) adds a generator based on Odin's
`core:math/big`. Its sampling order follows [the Go sampler](../go/big.go).
The original typed `integers` API uses this same sampler for u128
intervals extending above the signed maximum. The [codec](hegel/tape.odin)
records minimal signed little-endian bytes for each wide choice.
The [reducer](hegel/shrink.odin) searches distances from the nearest
endpoint and reconstructs each trial using the full-precision origin.
[Regression tests](tests/native_test.odin) pin seven failure blobs on
both sides of the signed boundary and verify changed predicates. Three of
these exercise repeated sequences at 48, 128 and 147 bytes in
[short_deflate.odin](hegel/short_deflate.odin).

## IP addresses and UUIDs

[These native generators](hegel/addresses.odin) are local additions.
The ordered networks follow Hegel's MIT-licensed special.rs, with
[license retained](LICENSE.hegel). [The engine](hegel/engine.odin)
records each internal field while leaving mutation spans to the enclosing
generator. The [F178 regression](tests/native_test.odin) checks the eleventh
address when a copyable octet would change the result.

The local sized iterator uses the native child stream, counts Unicode
scalars and stores disjoint intervals for character filters. The ordered
edge string pool follows Hegel GLOBAL_CONSTANTS_STRINGS under
[MIT](LICENSE.hegel). The worker encodes each byte draw in base64 and
reports a single choice per nonempty domain. Standalone replay validates
the tape tag, length, UTF-32LE scalars and domain before returning
the draw. An empty alphabet consumes no record. General shrinking
of byte strings and text remains open.
The standalone decoder requires the exact record count.

## Floating-point generation

[The sampler](hegel/floats.odin) extends the native generator API with
`floats(f32)` and `floats(f64)`. It uses the case stream and preserves
raw choice bits in the engine, including signed zeros and NaN payloads.
The JSON worker uses the widened projection directly. Converting to a
typed `f32` can discard NaN payload bits. The [native tests](tests/float_test.odin)
exercise typed draws and replay separately. General float shrinking remains open.

## Cloned streams

[branches.odin](hegel/branches.odin) follows the schedule and mutation
rules in [Aufheben's V engine](../v/hegel/branches.v). A child inherits
distribution weights and takes four words from the selected parent.
Only direct root draws enter the root's copy groups. Each clone reserves
a slot in the parent's tape when created. Its contents are encoded after
the callback so a later draw can revisit that child. The shared
[tape reader](hegel/tape.odin) checks all declared records before the
schedule consumes each stream's prefix.

[branch_shrink.odin](hegel/branch_shrink.odin) reuses Odin's scalar
searches and the descent order in [V's sibling reducer](../v/hegel/branch_two.v).
Coordinates measure distance from the legal integer nearest zero. The
engine adds the original arbitrary-precision origin back before each
callback. Sibling searches visit creation order and share cached verdicts
only for the same pair of values. Two choices in a single child also use
[coordinated passes](hegel/branch_pair.odin) following
[V's pair searches](../v/hegel/branch_pair.v). These can move part of
one value to the next, lower duplicates together and retry displaced
values under narrower bounds. Interrupted probes retain the depth and
partial draws needed to reconstruct the nested observation spans.

## Short DEFLATE blocks

[The short tape writer](hegel/short_deflate.odin) follows the match
search in [the Go port](../go/short_deflate.go). For each three-byte
key, a chain links earlier occurrences. The search checks up to three
predecessors per group, spending the group once a candidate passes
the suffix test. A longer match at the next byte can delay a match
shorter than 128 bytes. The writer uses fixed Huffman codes below
48 bytes and dynamic codes through 8,192 bytes. The 258-byte match has
its own length code with no extra bits.

The [header regression](tests/compression_test.odin) for F258 needs a
shorter code for a rare symbol. The writer limits header codes to seven
bits and literal and distance codes to fifteen. It assigns the longest
codes to the least frequent symbols first, breaking ties by symbol number.
Both [signed-list batches](../../properties/README.md#replay-signed-lists-across-a-compression-boundary)
matched all 171 requests each.

## Large dependent intervals

The generation worker compares both endpoints with `big_cmp` and
passes the ordered values to `big_integers`. See
[`big_dependent_interval`](tests/native_test.odin) for a 257-value
interval starting at 2¹²⁸. This path supports generation only.

### Replay by total

The `counted-sum` replay path reuses the counted reader. Divisibility and
both failure bounds apply to the consumed readings’ sum. The leading
count and unused suffix contribute nothing. With `shrink: false`,
generation stops at the first failure. The worker selects only the `.Generate` phase in `Settings`.
With `shrink: true` and `fail_at: 0`, the counted reducer can reach an
empty packet. Complete probes use the sum, interrupted probes retain
their partial tape. A positive threshold of one
also works when the first failing packet starts with a positive reading.
This subset uses maxima through ten without filtering. After retaining
one reading, the reducer can lower it to one. A first reading of zero
and thresholds above one remain open.
