# Fortran implementation notes

**From scratch.** No Fortran frontend appears in the pinned upstream inventory.
The [module](aufheben.f90) implements the runner, stream splitting,
case-specific gamma weights, probability thresholds, bounded integer
distribution and landmark pools in Fortran. Generation uses the system
math function `log2`. Replay uses system zlib for decompression. There is no link to Hegel or to
a different port.

Sampling follows Hegel 0.53.8 as described by
[the project's Python sampler](../python/hegel/randomness.py). See
[Hegel attribution](LICENSE.hegel). The mantissa and tail calculations
depend on binary64 rounding and the system math library. The
[maintenance guide](MAINTENANCE.md) gives build commands and the current scope.

## Rounding far from zero

Seed 16633418762892719438 and budget 32 expose a one-ULP difference
on callback 13 in [the native test](tests.f90). In the interval
[72057594037927934, 1152921504606846979], the initial version used
a quotient of natural logarithms and subtracted one after exponentiation.
It drew 208145950648348576. Using `log2` and
`expm1` recovered the reference value 208145950648348608.
The native test guards that specific draw. The [differential command](MAINTENANCE.md)
also matched 192 fresh histories over eight scalar families with
hegeltest 0.6.1 and libhegel 0.53.8.

## Tuple generation

[The product module](products.f90) parses the nesting once and records
a sequence of leaf constraints and a layout. Each callback uses one
case for all leaves. The reported draw follows that layout and the
choice nodes remain flat. [Native tests](tests.f90) compare a nested
product with and without a forced prefix, including the next integer
draw to detect any change to the random stream.

## Copying repeated Boolean spans

The [scheduler](products.f90) groups spans by generator shape in order
of first appearance, following [the Prolog model](../prolog/products.pl).
The first probability must agree before selecting a donor. It compares
the proposed tape with prior observations before restoring any forced
fields. A copied callback still advances the parent by one child stream.

The [test](tests.f90) at seed 1 and budget 12 draws two pairs, each
starting with a fair flag. The second fields are forced false and true
respectively. Callback ten returns `[[false,false],[true,true]]`.
Copying the first pair at callback eleven yields
`[[false,false],[false,true]]`, retaining the required last flag.

## Copying mixed pairs

Integer and Boolean leaves have distinct span groups. For a repeated
tuple, the first leaf must have matching constraints. Later fields may
need repair. An out-of-range integer becomes the neighbor of the valid
value closest to zero, preferring the positive direction. A singleton
keeps its only value.

The [regression](tests.f90) uses seed 1 and budget 12 with two fair flags,
each followed by an integer. The intervals are [−5, −3] and [8, 10].
Case ten gives `[[false,-4],[true,10]]`. Copying the first pair onto the
second gives `[[false,-4],[false,9]]` at case eleven. The final draw is
`[[true,-4],[true,10]]`. The worker matched all 128 mixed histories
alongside the 480 Boolean histories.

## Signed 128-bit tails

If two CDF endpoints coincide, the sampler draws a uniform offset.
Four 32-bit limbs per factor let the [sampler](aufheben.f90) retain
both halves of the product. The high half determines the offset. The
low half can trigger another sample for rounding. The decimal encoder
compares both signed bounds directly so the most negative 128-bit
integer never passes through an overflowing absolute value.

For seed 6746062367690147287 and budget 31 in [−2⁶⁵, −2⁶⁴ − 1],
the system `expm1` produced −25896504526037348352 at callback 15.
Rust produced −25896504526037352448, one binary64 step away. The
[Fortran translation](aufheben.f90) of the [C++ reduction](../cpp/include/hegel/integers.h)
now follows the same rounding sequence as the reference. See the
[SunPro license](LICENSE.expm1). The [tests](tests.f90) also check
callback 19 of seed 8783901038470446337, where the same difference
shifted the first parent of an unsigned dependent triple by 2,048.

## Dependent copies

After ten successful callbacks, the scheduler can try up to five
copies from a freshly drawn triple. It checks that the selected slots
have identical constraints and rejects previously seen raw proposals.
Only then does it recalculate the third interval from the new parents.
If a proposal changes a parent, both parents agree and the interval
collapses. The scheduler advances the child stream for every callback,
including one that uses a copied row.

## Integer replay

[Recordings](recordings.f90) decodes V1 integer choices including the ten
fixed-width tags, checks nested records to depth 100 and returns the
consumed choices in minimal signed form. It converts bytes to decimal in
groups of nine digits. Replay accepts up to 4,096 bytes per consumed value
and 1 MiB of decoded data. The worker caps input lines at 131,071 characters.
Affine replay uses signed 64-bit operands and 128-bit intermediate results.
Generation and shrinking retain their existing limits.

### Choosing the recording format

[The Fortran writer](short_deflate.f90) follows the
[Python port](../python/hegel/short_deflate.py) of miniz_oxide 0.8.9
under [its MIT license](LICENSE.miniz). It builds a single DEFLATE
block, using fixed Huffman codes for bodies of 9–47 bytes and dynamic
codes for 48–8,192 bytes. It emits the compressed form only if the
entire zlib stream is shorter. Ties stay raw.

The writer limits codes to 15 bits for data and seven bits for the
header. When a code exceeds the limit, it redistributes lengths by
frequency and symbol order as miniz_oxide does. The regression test
uses 31 signed integers reduced from seed 713414. Two header symbols
would otherwise need eight bits. Two longer [native tests](recording_tests.f90)
exercise distance codes 24 and 25 by repeating a value 5,579 and 8,171
bytes later. Bodies over 8,192 bytes stay raw and can differ from the
reference.

The reader still uses system zlib. To compare the writer to the pinned
reference after `make test`, run from `properties` in the oracle environment.

```sh
python recording_widths.py --compression-edges --worker fortran ../implementations/fortran/build/worker --out /tmp/fortran-edges.json
```

## Integer list replay

The output array size sets the maximum for `replay_list`. Leave
`minimum` and `used` out for a fixed list. To read a variable list,
pass both and use only the first `used` entries after a successful call.
The [reader](recordings.f90) returns decimal strings.

The worker accepts sizes from 0 to 255, signed 64-bit bounds and a
128-bit sum. Equal length bounds consume only integers. Different
bounds introduce a Boolean before each integer and a final stop.
Below the minimum, a forced continuation consumes any valid choice.
At the maximum the reader writes a forced stop even if no slot
remains. Between those limits, an ordinary decision requires a Boolean.
The entire declared suffix must parse. Only consumed elements are
range-checked and saved.

The sum fails inside the inclusive window from `fail_at` through
`fail_through`. Omit `fail_through` for a lower threshold alone.
The [marker comparison](../../properties/variable_markers.py) matched
432 requests per seed at 8423141 and 8423149. Replay tests parity and divisibility on the exact
sum before the failure window. The worker reports a rejected list only
when requested. List generation and shrinking remain open.

## Counted replay

[Try the meter example](examples/README.md#how-many-readings-fit). `replay_counted`
reads the count first, then reopens the recording for exactly that many
readings plus the count. `values(0)` is the count and `values(1:)` holds
the readings. Only use the outputs when `ok` is true. Bounds are
nonnegative signed 64-bit integers. The fixed reader has 1,025 slots,
so the count can reach 1,024. The maximum never sets the allocation size.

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

[`reduce_to_empty`](examples/README.md#can-the-failure-survive-an-empty-sample)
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

[`reduce_window`](examples/README.md#what-if-an-empty-sample-passes)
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

[`counted_total`](recordings.f90) takes the zero-based array returned
by `replay_counted`. It widens the readings in `values(1:)` to 128 bits
before summing. Even 1,024 maximum signed 64-bit readings fit. An empty
packet contributes zero. In `counted-sum` replay the worker applies
`multiple_of` and the inclusive failure interval to that total, keeping
the original choice nodes and canonical prefix.

### Generate packet totals

Pass `sum_readings=.true.` to [`series%start`](aufheben.f90).
A rejected sum cannot seed a copy. Use `series%confirm_total` to
obtain the four unreported checks and the unchanged final tape.

For `shrink: false`, use a nonnegative `fail_at`, `lo = 0`,
`hi` from 1 through 10 and a budget from 1 through 24. Optional
`multiple_of` filters totals before testing the inclusive failure window.

With `shrink: true` and `fail_at = 0`, the empty packet always fails. After five confirmations, the counted reducer
checks each complete proposal against the sum and reports interrupted
proposals before filtering. The maximum count may reach 65 for budgets
above one. A single random case supports maxima through 10.

### Keep one unit

[`reduce_window`](aufheben.f90) also supports
`fail_at = 1` when `hi` is 1 through 10, no filter excludes one and
the first failing packet starts with a positive reading. When that
reading exceeds one, the reducer tries it twice as a count without
drawing a suffix, unless it equals the initial count. It then accepts
`[1,1]` and sweeps twice, skipping cached singletons. A leading one
needs only one sweep. Other positive minima remain unsupported.

## Scalar windows

The [Fortran reducer](scalar.f90) follows the pass order in Aufheben's
[C model](../c/scalar.inc). It runs entirely in Fortran. It ranks signed
distances from the nearest in-range value to zero and caches attempts.
A proposal can be inspected before adoption. The worker tests both
divisibility and parity on the projection before the failure window.
The blob stores the underlying integer. This search is local and can
stop above a smaller failing multiple.

The JSON-lines worker accepts signed 64-bit raw bounds for failures.
Generation without a failure window uses the 128-bit sampler. The
scalar worker uses Fortran decimal columns and long division for maps,
thresholds and positive divisors, following the Pascal arithmetic.
Replay and generation classify the same signed decimal images. The
request reader limits lines to 131,072 characters. Nonzero shrink targets, weighted integer choices and
general multi-choice reduction remain outside this scalar path. The
public callback search still uses its own bisection schedule.

## Prefix replay and wide products

The native case methods begin_prefix and finish_prefix use the same V1
decoder and encoder as replay_case. A forced Boolean occupies a position
without reading its previous type. An ordinary draw requires a compatible
value at its own position. The returned prefix omits unused suffixes.
Strict replay_case still requires the full tape.

The product scheduler stores raw signed 128-bit integers and applies
[decimal maps](scalar.f90) only to callback values. Use draw_wide when
requesting the raw array outside the default integer range. The original
draw entry point still accepts default integer arrays. The worker compares
nested tuples recursively and treats tagged decimal integers as leaves.
See the [typed replay law](../../properties/typed_slot.py).

Filtered dependent triples
--------------------------

`dependent_series%start` accepts optional `multiple_of` and `even_only`.
Read `accepted` from `next` to distinguish rejections. The series records
all completed triples for duplicate suppression. Only accepted triples
consume the valid budget. A fresh accepted triple can donate choices once
ten have passed. The worker checks the third value against both sorted
endpoints on replay and returns the consumed prefix with its constraints.
Generation uses signed 128-bit bounds. Decimal replay can cross that limit.
[Filtered search](../../properties/dependent_failure.py) still exposes
missing shrink histories.

[Dependent replay](../../properties/dependent_gate.py) checks parity
and divisibility on the third choice before the assertion. With
`observe_rejection: true` a rejected callback returns the consumed
prefix and all three choice nodes. Ordinary failure replay still
reports an error on rejection.
