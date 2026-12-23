# Smalltalk implementation notes

**From scratch.** [Aufheben.st](Aufheben.st) defines a Pharo stream and
a block-based property runner. Its generator algorithms follow the
project's [Python sampler](../python/hegel/randomness.py) and Hegel's
distribution. See the [Hegel license](LICENSE.hegel) and the [SunPro
notice](LICENSE.expm1) for the inverse tail. No upstream Smalltalk
binding was present in the pinned inventory. The worker uses Pharo's
STONJSON and standard streams. It runs entirely in the image, without
FFI or a reference engine. Only the verifier opens fixture files.

## Large integer span regression

[Tests.st](Tests.st) includes a counterexample reduced by the Prolog
campaign. For seed 3569362060064302749 and budget one, the interval
[0, 2¹⁰²⁴] produces 52233097932781. The first Pharo worker rejected the
request during conversion of the span. It now caps the distribution
argument at the largest finite binary64 and samples the magnitude with
integer arithmetic.

## Nested Boolean products

The [adapter](Protocol.st) uses [a variable-length scheduler](ListGeneration.st)
for tuples and lists. `AufhebenProduct` also exposes fixed products directly. The result keeps the nested array
shape and the observations retain individual leaves in draw order.
[Tests](Tests.st) compare 32 streams with and without a forced prefix,
including the next random word and the exact constraints. The worker
matched 192 plain, forced, fair and weighted tuple histories through
budget ten. It also matched 192 repetitions at budget 24 and 96 regrouped layouts
with budgets through 32.

The generator groups repeated subtrees by shape and records separate
generator and raw flag spans. Each successful proposal still spawns a
new child stream. The [test at seed 1](Tests.st) copies a pair ending
in false into a pair that must end in true. Only the first flag of the
destination pair changes. Forced values are restored after the raw
proposal passes the history check. See the [Prolog model](../prolog/products.pl)
for the shared scheduling rules.

## Copying mixed pairs

Integer and Boolean leaves have distinct span groups. For a repeated
tuple, the first leaf must have matching constraints. Later fields may
need repair. An out-of-range integer becomes the neighbor of the valid
value closest to zero, preferring the positive direction. A singleton
keeps its only value.

The [regression](Tests.st) uses seed 1 and budget 12 with two fair flags,
each followed by an integer. The intervals are [−5, −3] and [8, 10].
Case ten gives `[[false,-4],[true,10]]`. Copying the first pair onto the
second gives `[[false,-4],[false,9]]` at case eleven. The final draw is
`[[true,-4],[true,10]]`. The worker matched all 128 mixed histories
alongside the 480 Boolean histories.

## Dependent triples

`AufhebenDependent` reuses the product scheduler. The source case records
the three integer constraints when copy attempts begin. A copy involving
the third draw requires the original endpoints to span the full interval.
After a copy, the third draw and its choice node use the new endpoints.
Subsequent attempts still refer to the original case.

The [native tests](Tests.st) repeat a schedule to check isolation and
exercise a 128-value interval starting at 2¹³⁰. Pharo integers preserve
the bounds without enumerating the interval. The worker matched 192
dependent histories and 42 histories varying the callback budget.

## Integer replay

`AufhebenIntegerTape` in [Aufheben.st](Aufheben.st) decodes raw and
zlib-compressed V1 envelopes. It checks the length of each declared
record, including unused records and nested clones. Legacy fixed-width
tags preserve signedness. The arbitrary-width tag uses little-endian
two’s complement. The encoder writes the consumed prefix with each
integer in its shortest signed representation.

The [worker](Protocol.st) replays lists of 0–1,024 integers. It checks
each consumed integer against the current bounds before recording it. One list draw contains the values and each
integer has its own choice node. The inclusive failure window applies to
the sum, which is zero for an empty list.

When the length bounds differ, `replayList:minimum:maximum:from:to:`
consumes a marker before each integer and a final stop. Required
continuations and the maximum-length stop consume any available slot.
The forced final stop may be absent. Optional decisions require a
Boolean. `encodeAll:withMarkers:` saves these decisions, while fixed
lists still use the integer-only encoding. The native tests check the
sum window, optional marker errors and the exact compressed recording
after restoring an omitted stop. List generation remains open.

`AufhebenShortDeflate` implements a single DEFLATE block in Pharo,
following the [Python encoder](../python/hegel/short_deflate.py) and
miniz_oxide 0.8.9 under [MIT](LICENSE.miniz). It searches matching triples
with one-byte lookahead. Bodies of 9–47 bytes use fixed codes and bodies
of 48–8,192 bytes use dynamic codes. The writer keeps raw bytes on ties
and outside those sizes. Longer tapes can differ from the reference.

Header codes can use at most seven bits. The writer redistributes any
overlong codes, ordering leaves by frequency and then symbol. The
[native tests](Tests.st) compare the full 31-item recording that exercises
this branch and decode both signs at the upper size boundary.

The worker checks the recorded value against the current input bounds
before drawing. For an affine map, the trace includes the underlying
choice and the projected result. The predicate tests the projected result.
The replay checks passed 800 wide integer probes, 1,682 scalar probes
and 58 signed-boundary probes.

## Mapped fields

An interval associated with a mapping block adds a map span around the integer generator and its
primitive choice. Copy scheduling and duplicate detection use the raw
integer. The destination applies its own mapping to that integer. The
worker matched 48 varied-budget `affine-copies` histories at seed 1473073.

## What the verifier checks

[Verify.st](Verify.st) compares the full callback sequence and result,
then runs each saved failure through replay and compares the returned
recording. It converts fractional JSON inputs to binary64 because STON
can read a subnormal such as `5e-324` as a Fraction. Integer choices stay
exact. [Tree.st](Tree.st) covers binary trees. [Collections.st](Collections.st)
handles retries and dependent collections. An interrupted retry still
consumes a choice prefix. [CollectionTests.st](CollectionTests.st) checks
the next callback when that prefix occurs again.

[ScalarShrink.st](ScalarShrink.st) searches in the original integer
domain. [ListShrink.st](ListShrink.st) specializes in sum thresholds
with a zero lower bound, a positive upper bound and variable length.
[ListShrinkTests.st](ListShrinkTests.st) checks both partial deletions
at the required minimum and exhaustion of the continuation budget.

## Two digits and filtered alphabets

The fixed-pair mode of [ListShrink.st](ListShrink.st) stores only the
two integers. It tries zeroing both, swapping digits and transferring
value between them. A candidate that runs out of digits during replay
can still produce an interrupted callback. [The tests](ListShrinkTests.st)
check two consecutive interruptions with the same prefix.

[Characters.st](Characters.st) splits the requested alphabet at each
addition, exclusion, codec bound and surrogate boundary, then merges
adjacent intervals. The generator uses the same stream as single-character
text. [The tests](CharacterTests.st) also compare the next random word.
The supported codecs are ASCII, Latin-1 and UTF-8.

## Counts and branches

[Counted.st](Counted.st) reads one length followed by that many public
integer draws. Its reducer handles predicates on the count with lower
domain bound zero and maximum up to ten, plus zero minima at larger
bounds. The [replay adapter](Protocol.st) uses the recorded count to
recompute each element's bounds. Its integer reader takes up to 1,024
choices, including the count. A changed predicate can pass. A missing
predicate cannot reproduce a failure.

[Streams.st](Streams.st) stores child choices inside their parent.
[ClonePairs.st](ClonePairs.st) reduces two integers in one branch.
[Siblings.st](Siblings.st) reduces two branches in creation order,
even when the callback reads them in reverse. All three use Pharo's
own stream and recording code. The span identifiers follow the pinned
Python frontend. These reducers specialize in the tested schedules
and predicates. Arbitrary nested callback programs remain open.

### Replay by total

The `counted-sum` replay path reuses the counted reader. Divisibility and
both failure bounds apply to the consumed readings’ sum. The leading
count and unused suffix contribute nothing. With `shrink: false`,
generation stops at the first failure. The worker copies the first failing observation for the four hidden confirmations and the final event.
With `shrink: true` and `fail_at: 0`, the counted reducer can reach an
empty packet. Complete probes use the sum, interrupted probes retain
their partial tape. A positive threshold of one
also works when the first failing packet starts with a positive reading.
This subset uses maxima through ten without filtering. After retaining
one reading, the reducer can lower it to one. A first reading of zero
and thresholds above one remain open.
