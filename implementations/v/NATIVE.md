# V implementation notes

**From scratch.** The entry point is [hegel/engine.v](hegel/engine.v).
There is no upstream V frontend to patch. The V API exposes generators,
verdict callbacks, checks and replay. The engine has no Rust dependency.
The worker and verifier are V programs built with the same compiler.

The integer distribution and shrink passes follow the observable
behavior of Hegel and algorithms in the independent Aufheben Zig port.
See [Hegel attribution](LICENSE.hegel) and the [SunPro notice](LICENSE.expm1)
for the exponential tail calculation in [hegel/stream.v](hegel/stream.v).
The V standard library supplies math, JSON, base64 and zlib support.

The [sized generator](hegel/sized.v) implements byte sampling, Unicode
scalar ordering, codec bounds and typed replay. It follows the Zig
implementation and uses Hegel’s [ordered text constants](hegel/constants.v)
under the same MIT attribution. [Native tests](hegel/sized_test.v)
exercise scalar counts, overlapping ranges and malformed tapes.

The [protocol entry point](main.v) projects typed values onto the
portable wire format. The [verifier](verify.v) reads the corpus only
when given a directory argument. No fixture is loaded in worker mode.

See [the guide](MAINTENANCE.md) for supported generators, compiler revision,
measured results and remaining gaps.

The [list reducer](hegel/list_shrink.v) follows the native Python
port’s span deletion, duplicate reduction, offset and redistribution
passes. V schedules fixed-pair probes separately from sorting. The
[regression tests](hegel/list_replay_test.v) check their ordering and
replay a minimized list under both the original and a changed property.

The [collection replay API](hegel/list_replay.v) reads integer list and
counted tapes using the [native reader](hegel/tape.v). It checks every
declared suffix before running the property. The [worker](list_replay.v)
compares list sums and thresholds with V's standard big integers.
The [native tests](hegel/list_replay_test.v) replay generated lists and
check forced markers, changed predicates and count-dependent bounds.
For F220 the reader advances over a supplied forced slot using the
record length, so an integer, byte string or nested stream consumes
exactly one slot. The list bounds determine the canonical marker.
A forced final stop may be omitted. Missing ordinary markers and
malformed records remain invalid.

**Unsigned choices.** The V sampler shares a generic integer distribution
across signed and unsigned domains, following [Go's sampler](../go/stream.go).
The [unsigned API](hegel/unsigned.v) flips the high bit before passing
bounds to the signed mutation scheduler. That transformation preserves
order and equality. Sampling uses the original unsigned coordinates.
The worker tags values and constraints at and above 2⁶³ as decimal strings.

The [composition runner](hegel/composition.v) keeps unsigned bounds and
values together as an optional `UnsignedChoice`. Signed and unsigned
fields share the integer span label. Before copying, the scheduler
checks both leading bounds. When replaying an interior choice against
different bounds it verifies the range before converting between signed
and unsigned representations. The tape writer uses the wide codec so
the high bit of an unsigned value survives a round trip.

**Wide scalars and dependent triples.** The [V sampler](hegel/wide.v) follows
[Blood's wide generator](../blood/wide.blood) with V's standard
`math.big` arithmetic. Within signed 128-bit bounds the fallback multiplies
a pair of random words by the interval size. Beyond those bounds the
sampler chooses a magnitude width, fills its low bytes and rejects
values above the available range. Only distribution calculations use
floating point. Recorded draws and constraints stay integral. For a
dependent triple the generator assigns each distinct value an integer
ID. The [series scheduler](hegel/series.v) compares these IDs when
choosing which spans to copy. The generator then checks the exact
copied value against the new third interval.

**Wide integer replay.** The [V codec](hegel/wide_replay.v) uses the
existing envelope and nested-record validator. It decodes signed and
unsigned fixed-width integers and variable-length two's complement
records. The writer uses the minimum signed byte width and encodes the
full four-byte length field. The shared tape reader accepts payloads up
to 64 KiB, with separate room for the envelope tag and base64 padding.

The [wide reducer](hegel/wide_check.v) translates narrow intervals into
signed offsets, preserving sign and whether zero is reachable. It translates
every attempt back before calling the property and recording the trace.
The [single-block compressor](hegel/short_deflate.v) follows the Go port
and miniz_oxide 0.8.9 ([license](LICENSE.miniz)) through 8,192 payload bytes.
Larger tapes may have different envelope bytes.

The [F258 regression](hegel/short_deflate_test.v) decodes a 31-item
signed list and writes it again. A header width of eight would overflow
its three-bit field. V now redistributes the widths to keep them at
seven or less. The original bytes come back exactly. V matched all
171 requests in each [signed-list batch](../../properties/README.md#replay-signed-lists-across-a-compression-boundary).

**Child streams.** [BranchPlan](hegel/branches.v) derives four state
words from the selected parent and inherits the parent's weights. It
groups parent choices for copy attempts and stores child choices by
creation order while preserving the callback order separately.
[Scalar descent](hegel/shrink.v) retries structural deletions at each
level and retains interrupted trials. The [worker](branches.v) projects
the pinned frontend's generator and primitive spans, including zero-width
spans when a deletion interrupts the leaf draw.

[Sibling reduction](hegel/branch_two.v) visits children in creation
order. The callback receives values in draw order. A previous verdict
is reusable only when both coordinates agree. [Paired reduction](hegel/branch_pair.v)
compares two integers in one child lexicographically, schedules improving
passes first, and can transfer part of a sum between coordinates. The
two reducers share the scalar search. They use arbitrary-precision
origins and bounded signed distances. [Native tests](hegel/branches_test.v)
check final values, interrupted deletions, accepted attempts and replay
after changing the failure predicate.

**Counted generation.** The [count reducer](hegel/counted.v) adapts the
[Go passes](../go/counted.go) to V. Traces include diagnostic probes,
partial draws and continuation attempts. Mutating a count can make an
element too large. Generation replaces it with the first nonzero legal
choice when available. Explicit replay rejects the incompatible tape.
[Native tests](hegel/counted_test.v) check that distinction and exercise
all minimum counts from zero to ten with fixed and varying element bounds.

**Composition.** [Shape generation](hegel/composition.v) uses structural
labels and ordered choice spans following [the native Python engine](../python/hegel/engine.py).
The mutation cache distinguishes Booleans from integers. A child draw
can reuse a compatible span even when its transformed output differs.
[Tests](hegel/composition_test.v) cover distinct paths with identical
outputs, repeated mappings and duplicate rejection above 2⁵³.

**IP addresses and UUIDs.** The [V generator](hegel/address.v) uses
the special network order from Hegel's `special.rs` ([license](LICENSE.hegel)),
transcribed via the [IPv4](../python/hegel/ipv4.py) and
[IPv6](../python/hegel/ipv6.py) tables. V draws exact wide offsets and
retains the two original UUID words before setting version and variant
bits. [Native tests](hegel/address_test.v) compare masked and unmasked
traces and check the optional nil branch, mixed addresses and a /32.

**Floating-point generation and replay.** The [sampler](hegel/floats.v)
follows the distribution and width rules in the [independent Python
port](../python/hegel/floats.py). Each V child stream now retains the
17 weights it already sampled. Choice tapes store binary64 words.
Binary32 overflow uses the raw significand to select a finite value.
The [worker](floats.v) uses the platform C library's decimal conversion
and V's shortest decimal formatting. [Native tests](hegel/floats_test.v)
cover domains, changed bounds, NaN payloads and replay across seeds.

**Binary trees.** The [V tree generator](hegel/tree.v) follows the
[recursive profile](../python/hegel/recursion.py) with a constant arity of
two. The composition scheduler can copy nested subtrees, pairs, leaves and
branch decisions. An attempted leaf past the cap consumes a decision and
no integer. On replay, forced decisions ignore their recorded values and
a missing forced final stop is reconstructed. The [native tests](hegel/tree_test.v)
check the consumed choices, retry probability and depth and leaf limits.

Address replay uses the same generator with a tape reader. The reader
checks each index and offset against the selected network, including
offsets wider than 64 bits. A nil UUID consumes only its Boolean decision.
Replay validates the structure of trailing records and omits them from
the returned blob.

## Weighted Boolean leaves

The [worker decoder](composition.v) maps ordinary and weighted Boolean
leaves to one [native shape](hegel/composition.v). Each leaf carries
its probability. The copy scheduler compares probabilities before
using a donor, while structural labels treat both kinds alike. The
[regression tests](hegel/composition_test.v) include nested forced
endpoints, default and biased choices, an invalid probability and
a callback beyond the mutation boundary.

### Replay a total

[The sequence predicate](list_replay.v) receives the packet from
`Counted.inspect` and sums `xs[1..]` with `math.big`. The leading
count still determines the reading bounds. Run
`v -cc tcc test list_replay_test.v` to check the threshold and
the canonical prefix.
The [`counted-sum` example](MAINTENANCE.md#which-readings-enter-the-total)
shows how to change the predicate on a saved packet.

### Generate packet totals

[`Counted.check_total`](hegel/counted.v) passes the sum of the readings
to a native callback. It confirms a failure four times and emits the
original choices in the final event. Run
`v -cc tcc test hegel/counted_test.v` to compare the two limits.

For `shrink: false`, use a nonnegative `fail_at`, `lo = 0`,
`hi` from 1 through 10 and a budget from 1 through 24. Optional
`multiple_of` filters totals before testing the inclusive failure window.

With `shrink: true` and `fail_at = 0`, the empty packet always fails. After five confirmations, the counted reducer
checks each complete proposal against the sum and reports interrupted
proposals before filtering. The maximum count may reach 65 for budgets
above one. A single random case supports maxima through 10.

### Keep one unit

[`Counted.check_unit_total`](hegel/counted.v) also supports
`fail_at = 1` when `hi` is 1 through 10, no filter excludes one and
the first failing packet starts with a positive reading. When that
reading exceeds one, the reducer tries it twice as a count without
drawing a suffix, unless it equals the initial count. It then accepts
`[1,1]` and sweeps twice, skipping cached singletons. A leading one
needs only one sweep. Other positive minima remain unsupported.
