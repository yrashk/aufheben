# Free Pascal implementation notes

**From scratch.** There is no upstream Pascal binding involved. The
[generator](hegel.pas), case scheduler, bounded integer sampler, three-draw mutation
logic and comparison worker are written in Object Pascal. The sampler
follows the algorithms in Aufheben's Go implementation and the pinned
Hegel behavior. [Hegel's MIT notice](LICENSE.hegel) is retained. The
positive inverse-CDF tail uses the [SunPro reduction](LICENSE.expm1).
The system math library provides elementary functions. The worker uses
FCL JSON. No Rust library, other language worker or fixture lookup is
involved at runtime.

[WideInts](wideints.pas) represents signed 128-bit scalar values in two
words. The sampler uses four 32-bit limbs per operand for the uniform
fallback when floating-point endpoints coincide. The worker preserves
large integers as tagged decimal strings. The original 64-bit product API calls
the signed 128-bit scheduler through a narrowing adapter. The worker
uses GenerateWideProduct directly. Decimal maps retain the raw integer
even when the projected value exceeds that width.

[IntegerTapes](integertapes.pas) uses FCL Base and paszlib for raw and
compressed recordings. It validates every declared choice, including
nested clones through depth 100, and reads a requested prefix of integers.
The decoded tape limit is 1 MiB and each consumed integer may use up to
4,096 bytes. The worker also supports checked signed 64-bit affine
projections. Generation still uses the existing bounded sampler.

The [worker](worker.pas) replays integer lists with length bounds from zero through 1,025. It
checks the interval on the consumed prefix only, returns one list draw,
and evaluates the sum against an inclusive failure window. Elements fit
signed 64-bit integers. The worker adds their decimal values and tests
parity and divisibility on the final sum. An empty list sums to zero.

`ReplayIntegerList` reads a continuation slot before each variable-length
element. Before the minimum, the slot can contain any well-formed record.
At the maximum the stop is forced even if the recording ends there.
An ordinary decision must be a Boolean. Fixed lists use the same parser
without continuation slots. The worker reports the current continuation
probability, the forced flags and the canonical consumed choices.

General shrinking, standalone corpus verification,
wider integer generation and general collection generation remain open.
Structural copy proposals cover counted readings, dependent triples and
fixed mixed products. Public
properties can still draw multiple values with dynamic bounds.

Weighted Boolean choices compare the entire unsigned word to the
truncated product of the binary64 probability and 2⁶⁴. The native tests
check a transition between two adjacent probabilities and verify that
drawing at both forced endpoints leaves the next draw unchanged.

The worker traverses mixed Boolean and integer products left to right in one case. It
rebuilds tuple nesting in the draw and flattens choice nodes without
omitting forced values. The [product scheduler](products.pas)
groups spans by shape before comparing the leading constraints of a
selected pair. It checks raw proposals against previously consumed tapes,
then starts a child stream and restores forced choices. An out-of-range
integer takes the first alternative to the shrink target, moving up
when possible and down otherwise. Singleton ranges stay fixed. Five proposals
may follow each fresh callback starting with the tenth.

[ShortDeflate](shortdeflate.pas) follows the Python port of
[miniz_oxide 0.8.9](LICENSE.miniz) in Object Pascal. It tries a single
block for 9 through 8,192 bytes. A body under 48 bytes uses fixed codes.
Longer bodies use dynamic tables. The writer keeps the raw body if
compression fails to save space.

The writer limits codes to 15 bits for data and seven bits for the
header. When a code exceeds the limit, it redistributes lengths by
frequency and symbol order as miniz_oxide does. The regression test
uses 31 signed integers reduced from seed 713414. Two header symbols
would otherwise need eight bits. Bodies over 8,192 bytes stay raw and
can differ from the reference.

## Counted replay

[Try the meter example](examples/README.md#how-many-readings-fit). `ReplayCounted`
reads the count first, then reopens the recording for exactly that many
readings plus the count. `Values[0]` is the count. `ElementLimit` returns
the upper bound used for the readings. Bounds are nonnegative signed
64-bit integers. One of the 1,025 slots holds the count itself, so a
count of 1,024 fits. A larger count raises `ERecording`. The existing
8,192-byte compression limit also applies to counted tapes.

The worker checks the failure window against the count. Changing the
window can yield a pass. Removing the predicate returns an error for
counted, scalar integer and affine replay. Both [division boundary
batches](../../properties/README.md#can-a-short-recording-outlive-the-generation-limit)
matched, as did edits to 128 original and 64 reduced recordings.
Counted failures can now shrink to zero as described below.

## Counted generation

The [sample program](examples/README.md#what-happens-when-the-count-changes)
generates a count in `0..maximum` and returns an array of that length.
The generation maximum ranges from zero through 65. The worker accepts
budgets of 1 through 1,000 and supports shared and independent bounds,
even counts and divisibility filters. The worker applies the filter
health check. The native iterator returns the acceptance flag on every
call so the caller can decide when to stop.

After ten accepted samples, each fresh nonempty accepted sample permits
up to five copy attempts. Only choices with matching bounds can exchange
values. The duplicate check compares the proposed choices before
truncation or extension. Two proposals that request the same longer
array can therefore produce different endings.

Both [the historical inputs](../../properties/reports/pharo-counted.json)
and a fresh varied-budget run at seed 8423258 covered `counted-draws`,
`sized-draws` and `counted-filter`. All 192 historical and 144 fresh
programs matched.

### Counted failures at zero

[`ReduceToEmpty`](examples/README.md#can-the-failure-survive-an-empty-sample)
takes an inclusive upper threshold. The worker supports `fail_at = 0`
and optional `fail_through` with the same generation limits and count
filters. A one-case budget starts with a random sample. Larger budgets
try zero first.

The history begins after the failing draw. It includes five confirmations,
each reduction attempt with its acceptance flag, and the final reproduction.
Counts above ten trigger a second sweep of nearby sizes. Each continuation
may draw up to 16 fresh readings. Predicates on the readings themselves
remain open.

At seed 8423255 the varied-budget comparison matched 24 programs each
for `counted-zero` and `counted-continuation`.

### Counted failures at one

[`ReduceWindow`](examples/README.md#what-if-an-empty-sample-passes)
takes the inclusive lower and upper bounds of the failure window.
For a lower bound of one, generation supports maxima from 1 to 10,
both sizing modes and an optional divisor of one. An even-count
filter changes the smallest failure to a pair.

The reducer first checks zero, keeps the first reading and tries
lowering it. If the shared bound changes, the reducer draws one
fresh reading for each retry. Longer requests are interrupted.
The last shrink attempt marked accepted can differ from the final
reproduction because an earlier probe already reached the minimum.

At seed 8423265 all 32 varied-budget `counted-one` programs matched.
An additional 220 runs covered every upper threshold at budgets one
and twelve. All 164 failures replayed with both the original predicate
and a raised threshold.

### Counted failures at two

The [pair example](examples/README.md#what-if-the-meter-reads-in-pairs) covers
the first admissible failing count of two. The worker supports
`fail_at = 2` with divisor one or two, and `fail_at = 1` with divisor
two. Maxima through ten support this reduction. Windows that contain
no admissible count still run the generator and its filter checks.

Before retaining the pair, the reducer tries one original reading
and three fresh ones. It tracks which singletons it has already
tried. A shared maximum can change the bounds for longer samples,
so the reducer can draw two more readings to probe those bounds.

At seed 8423275 all 24 varied-budget programs in each of `counted-two`
and `counted-filter-window` matched. Another 216 runs covered budgets
one and twelve with shared and independent bounds. All 114 failures
replayed with the original predicate and a raised threshold.

### Counted failures from three to ten

The [batch example](examples/README.md#what-if-exactly-three-readings-cause-a-failure)
shows how an exact length can survive a reduction. For a positive
lower threshold, the reducer rounds up to the first count accepted
by the divisor. It tries shorter prefixes and fresh readings before
lowering equal values together. A completed attempt with the same
prefix can rule out a redundant partial attempt. Shared bounds are
recomputed when the count changes.

This covers count-only failure windows with a generation maximum
through ten. Larger maxima with a positive failing count and predicates
on the readings themselves remain open.

At seed 8423285 all 80 varied-budget cases matched across the ten
families for three to ten readings and exact lengths. The strict
[historical comparison](../../properties/reports/counted-replay-shrunk.json)
also matched 64 shrink histories and 975 replay checks.

### Replay a total

[`CountedTotal(Tape, MultipleOf)`](integertapes.pas) returns an exact
decimal total for a packet from `ReplayCounted`. It uses `TWide` for
the sum of up to 1,024 readings and maintains the remainder separately.
An empty packet contributes zero. A failed divisibility check raises
`ERecording`. The worker compares the total to the inclusive failure
interval and returns the same canonical packet and choices as `counted`.

### Generate packet totals

Pass `True` for the final `UseTotal` argument to
[`TCountedSeries.Init`](hegel.pas). Check `LastValue` after `Next`.
Calling `ConfirmTotal` on a failure yields the four unreported checks
and a final copy of that packet.

For `shrink: false`, use a nonnegative `fail_at`, `lo = 0`,
`hi` from 1 through 10 and a budget from 1 through 24. Optional
`multiple_of` filters totals before testing the inclusive failure window.

With `shrink: true` and `fail_at = 0`, the empty packet always fails. After five confirmations, the counted reducer
checks each complete proposal against the sum and reports interrupted
proposals before filtering. The maximum count may reach 65 for budgets
above one. A single random case supports maxima through 10.

### Keep one unit

[`ReduceWindow`](hegel.pas) also supports
`fail_at = 1` when `hi` is 1 through 10, no filter excludes one and
the first failing packet starts with a positive reading. When that
reading exceeds one, the reducer tries it twice as a count without
drawing a suffix, unless it equals the initial count. It then accepts
`[1,1]` and sweeps twice, skipping cached singletons. A leading one
needs only one sweep. Other positive minima remain unsupported.

## One-choice failure windows

[ScalarWindows](scalarwindows.pas) implements the search in Pascal,
following the pass order in Aufheben's C scalar.inc. The worker orders
keys by distance from zero clamped to the interval and reflects wholly
negative intervals. It caches each trial and records the accepted raw
choice. Confirmation, shrink and final events use the current projection.
The public callback reducer has its own simpler schedule.

Single-choice failures accept signed or unsigned 64-bit integer bounds.
[DecimalMaps](decimalmaps.pas) evaluates affine projections using signed
decimal columns, following the C worker's carry algorithm. The raw choice
stays on the tape. Generation, trials and replay test parity on the last
digit and compute remainders by decimal long division. The coefficients,
positive divisor and projected result can exceed the raw draw width.
[WideInts](wideints.pas) remains the two-limb sampler for wide draws.
Weighted integer choices, other shrink targets and arbitrary-precision
raw scalar shrinking remain open.

## Replaying a changed tuple

[ReplayPrefix](hegel.pas) uses the callback codec to read the original
flat recording and return the consumed one. Forced Boolean slots can
overwrite another type or extend a short recording. Ordinary positions
still require the correct type and range. The existing Replay checks the
entire unchanged layout strictly. The worker uses ReplayPrefix and compares
nested Boolean and decimal fields in tuple order. The [release law](../../properties/flag_release.py)
checks that changing a probability back to an ordinary weight reads the
new recording. General tuple failure search remains open.

Dependent programs draw all three values using TCase.DrawWide.
The worker caches accepted and rejected triples and starts copy attempts
only after an accepted fresh triple and ten valid cases. Replay uses
ReplayIntegers and decimal comparisons to check the third value against
the actual endpoints. This allows wider recordings than generation.

[Dependent replay](../../properties/dependent_gate.py) checks parity
and divisibility on the third choice before the assertion. With
`observe_rejection: true` a rejected callback returns the consumed
prefix and all three choice nodes. Ordinary failure replay still
reports an error on rejection.

### Generating integer lists

The Pascal engine schedules fresh cases and up to five span-copy attempts
after a fresh accepted case reaches ten valid examples. The cache keys
are complete ordered integer arrays. A proposal hit consumes the selection
words but skips child creation. Fresh cases can repeat a cached sequence.
Variable length draws use the low byte of a random word for an optional
continuation. Forced markers consume no randomness. The worker shares
decimal sums and choice formatting with replay. Generation supports signed
64-bit bounds, lengths 0 through 64, budgets 1 through 1,000 and sum filters.
List failure search and shrinking remain unsupported.
