# SWI-Prolog implementation notes

**From scratch.** The public [aufheben.pl](aufheben.pl) predicates use
explicit stream terms and DCGs in [sampler.pl](sampler.pl). There is no
pinned upstream Prolog binding. The generator algorithms follow the local
[Python sampler](../python/hegel/randomness.py) and the pinned Hegel
engine. See the [Hegel license](LICENSE.hegel) and the [SunPro
notice](LICENSE.expm1) for the inverse tail. Runtime dependencies are
SWI-Prolog and its standard packages. The [worker](protocol.pl) uses
SWI's JSON library. Only the separate verifier reads fixtures.

## Large integer span regression

With seed 3569362060064302749 and a budget of one, drawing in
[0, 2¹⁰²⁴] must yield 52233097932781. The original sampler raised an
arithmetic exception when it converted the span to binary64. The
[regression checks](tests.pl) exercise this seed and 3569362060064302750,
which yields 659. The sampler now caps only the argument of the
distribution function at the largest finite binary64 and keeps the
integer bounds exact. The same fix covers the Logtalk client.

## Product generation

[products.pl](products.pl) compiles a generator tree to typed choices,
groups compatible spans in traversal order and projects the resulting
values back to nested lists. The copy scheduler follows the local
[Python runner](../python/hegel/engine.py). It draws proposals lazily
so a successful copy advances the parent stream before the next proposal.
Integer and Boolean constraints, including forced endpoints, are applied
at each destination. The public runner and the protocol share this path.

## IP address and UUID choices

The [address grammar](addresses.pl) threads the same child stream
through each field and emits raw integer and Boolean choices. Network
tables follow Hegel’s special.rs ordering. A fixed IPv4 prefix draws
one address directly. For a special range the generator records the
network index and a host offset, which can span 121 bits for fc00::/7.

UUID generation draws two unsigned 64-bit words. The version and
variant masks affect the displayed UUID only. With nil enabled, a true
Boolean gate skips both words. At seed 42 the ninth callback of a
nine-case run takes this branch. [Tests](tests.pl) also pin all four
combinations of mixed family and special range at that seed.

## Floating-point generation

The [sampler](sampler.pl) keeps the 17 gamma weights drawn for each child.
The [float generator](floats.pl) follows the [V sampler](../v/hegel/floats.v)
and Hegel’s native float generation. If the selected category has no
candidate, the fallback continues with the advanced stream. A rejected
category can still consume words.

[IEEE conversion](ieee.pl) uses integer significands for binary32
rounding, including ties at the subnormal boundary. Open bounds move
one step inward at the requested width before drawing. Both signs of
zero count as one value when excluding a bound. During binary64
boundary sampling, the successor of negative zero is positive zero.
The worker records the binary64 choice and the projected callback bits
separately. Float shrinking remains open.

## Single-float replay

[float_tape.pl](float_tape.pl) uses SWI’s Base64 and zlib libraries.
It checks the envelope, the choice count of one, the float tag and the
eight little-endian bytes of the raw binary64 word. The decoder limits
inflation to one byte beyond the expected 13-byte payload. The generator
then checks the raw choice against the current domain and applies the
same projection used for fresh draws. Encoding always emits an
uncompressed envelope.

Both workers matched all 36 [bounds probes](../../properties/float_bounds.py)
and 66 [rounding probes](../../properties/float_rounding.py). The latter
test both sides of binary32 midpoints and the transition to overflow.

## Dependent integer draws

The [product runner](products.pl) uses the same copy scheduler for
tuples and dependent triples. It keeps each donor’s three intervals
alongside its values. This lets the scheduler copy the third draw to
an endpoint only when their bounds agree. Once a copy changes either
endpoint, the third interval is computed again. An out-of-range final
choice becomes the closest allowed integer to zero.

For `dependent(-20,20)` with seed 42 and budget 12, callback ten draws
16, 4 and 6. The next two callbacks copy one endpoint onto the other.
The third interval collapses first to [4,4] and then to [16,16].
The [regression tests](tests.pl) check these bounds and the decimal
tags used for large values. On the wire the three draws are peers.

## Integer replay

The [envelope reader](v1.pl) shares raw and zlib decoding with float
replay. The [integer grammar](integer_tape.pl) accepts V1 signed
little-endian bytes and the ten legacy signed and unsigned widths.
It validates all declared records, including unused nested clones.
The current bounds apply to the consumed integers. The worker re-encodes
only those choices, removing redundant sign bytes. For example, the
three bytes `7f ff ff` represent −129 and become `7f ff` on output.

## When a recording becomes shorter

The [integer writer](integer_tape.pl) tries a single DEFLATE block for
V1 bodies up to 8,192 bytes. It keeps the compressed version only when
it saves space. The [Prolog encoder](short_deflate.pl) follows the match
selection in miniz_oxide 0.8.9 ([license](LICENSE.miniz)) and builds its
own Huffman codes. The fixed table applies below 48 bytes. Longer bodies
through 8,192 bytes use dynamic tables. The code length alphabet uses
at most seven bits. For bodies over 8,192 bytes the writer keeps the
plain body. Logtalk calls the same encoder through its SWI backend.

## Fixed integer list replay

`replay_list/4` reads a fixed prefix under the current integer bounds.
`integer_list_blob/2` serializes the list with one record per element.
SWI-Prolog sums the readings with arbitrary-precision integers.
The worker accepts `kind=list` on replay when `minimum` and `maximum`
agree and fall between 0 and 1,025. The entire declared suffix must parse,
but only the consumed prefix is checked against the bounds and saved.
The result has one list draw, one node per element and a failure when
the sum falls inside `fail_at` through `fail_through` inclusive. Omit
`fail_through` for a lower threshold alone. For variable-length replay pass `sizes(Min,Max)` instead of a count,
with 0 ≤ Min < Max ≤ 255. The reader consumes one marker per decision,
validates every remaining declared record, and writes the actual
continuations and stop with `marked_blob/2`. Filters on lists, list
generation and shrinking remain open.

## Counted integer replay

`replay_counted(integer(Low, High), Mode, Blob, Values)` requires
nonnegative bounds. The first integer must fit the range. It determines
how many readings follow, up to 1,024 so the count and readings fit the
1,025-record writer. In `each` mode each reading uses the original range.
In `shared` mode its range starts at zero and ends at the integer quotient
of the maximum and count. A zero count returns an empty list.

The worker tests the count against the failure interval. It returns a
flat sequence of draws starting with the count, one node per draw and a
new recording of the consumed prefix. Missing predicates, filtered counts
and incompatible recordings return errors. The replay maximum may exceed
the generation limit.

## Counted generation

`counted(High,Mode)` accepts integer maxima from zero through 1,024.
The callback receives the readings. The portable trace starts with the
count and applies filters to it. A rejected callback advances the child
stream and leaves the valid budget unchanged. After ten valid batches
a fresh passing case can supply five copy attempts. A copied count can
discard readings or require fresh choices. The [native tests](tests.pl)
cover both directions at seeds 16 and 8.

`check/5` returns the first counterexample. SWI-Prolog 9.2.9 aborted in
`trie_gen_compiled/2` when backtracking over the tabled integer landmarks
during the copy tests. The sampler now computes the same two sorted sets
once at load time and stores them together as a ground fact.

## Shrinking a count to zero

The [count reducer](counted.pl) uses the parent random state left by
generation. `run_counted/6` calls a count judge for each complete attempt.
Its history contains `step(Phase,Accepted,Draws,Verdict,Nodes)` terms.
Five confirmation attempts have no reported nodes. Size probes can draw
up to 16 fresh readings. A short recording can interrupt an attempt
before the judge runs. The final step reopens a recording of count zero.

Shrinking supports maxima through 65 when the empty sequence fails.
For a minimum count of one, see the next case.
The [tests](tests.pl) check a filtered run at seed 42 and two successive
reductions of repeated values at seed 7624080738303461111.

## Keeping one reading

When zero passes and one fails, the reducer supports maxima from 1 to 10.
The failure interval can stop at any count through the maximum. After
dropping extra readings the reducer tries the smallest value and checks
neighboring counts. Changing the shared bound can force fresh draws.
The native tests exercise an interrupted two-reading probe and a changed
failure interval on the final recording.

## Keeping a pair

With maxima from 2 to 10, count two can be the first failure because
one passes or because a filter rejects it. The reducer tries the original
first reading and three fresh readings before keeping two. It remembers
which single readings it has tried when it checks deletions. A shared
allowance triggers fresh draws only when the new element limit changes.
If the filter excludes the entire failure interval, generation continues
under the normal budget and health checks.

## Keeping three to ten readings

For positive failing minima through ten and a maximum through ten,
the [reducer](counted.pl) tries shorter counts in order. It reuses a
prefix and tries three fresh continuations for each count that passes
or is rejected. The first failing count determines the retained length.
At lengths three and above the reducer groups repeated values, tries
deletions and redistributes reductions across later readings. A prefix
of a previously completed shorter tape can avoid a redundant overrun.

The [regressions](tests.pl) distinguish a passing pair from a filtered
pair, check all six accepted steps in a ten-reading run and replay a
changed failure threshold. Element-dependent shrinking and positive
minima with maxima above ten remain open.

## Counted sums on replay

`replay_counted_sum/5` returns the consumed readings and their
exact integer sum. It uses the same reader and limits as `replay_counted/4`.
The `counted-sum` worker applies divisibility and the inclusive failure
interval to the sum of the readings. A zero count gives a sum of zero.
Replay returns an error for filtered totals and keeps the count
in the recording. To keep the first failure, set `shrink: false`,
`lo = 0`, `hi` from 1 through 10 and budgets from 1 through 24.
Filtered draws count toward the health check. A failure triggers four
unreported confirmations and a final replay.

[Empty basket shrinking](examples/README.md#shrink-to-an-empty-basket) requires
`shrink: true`, `lo = 0`, `fail_at = 0` and an interval that includes
zero. With budgets 2 through 33, `hi` can range from 0 to 65. With
one random draw, the upper limit is 10.

[One retained price](examples/README.md#keep-one-price) covers `shrink: true`,
`fail_at = 1`, `lo = 0` and `hi` from 1 through 10. The first failing
packet must start with a positive price, and one must fail on its own.
[Lowering a larger price](examples/README.md#lower-the-first-price) restarts
the count probes with that price reduced to one. Deleting the original
count gives two interrupted reads unless it equals the first price.
A zero first price and higher failure thresholds remain unsupported.
