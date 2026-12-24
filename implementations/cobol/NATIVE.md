# COBOL implementation notes

**From scratch.** No COBOL binding appears in the pinned upstream inventory.
[Data declarations](aufheben-data.cpy) and [procedures](aufheben.cpy)
form a native copybook API. Include both in the caller. The
[worker](worker.cob) uses the same procedures as the
[public example](examples/example.cob).

GnuCOBOL provides the XOR operation and mathematical intrinsics. Binary
words and decimal intermediates implement the 64-bit stream. The sampler
consumes both sets of gamma draws to keep the case cursor aligned.
The first four gamma draws weight the sampling branches for intervals
of more than 256 values. Smaller intervals include the endpoints in the
sorted landmark pool. No diffuse landmarks fall within signed 16 bits.

Following the [Pascal sampler](../pascal/hegel.pas), the continuous
distribution is linear between −256 and 256 and logarithmic in the
tails. For small magnitudes COBOL centers the CDF at zero and divides out the common scale
before interpolating between the two half-integer boundaries. The
[native checks](tests.cob) cover both tails and the full signed range.
A separate [tuple test](tuple-check.sh) crosses the upper transition
with five draws between 6 and 261. Boundary rounding and the gamma rejection
decisions may vary with compiler arithmetic.

Ported independently following the [Python sampler](../python/hegel/randomness.py)
and Hegel's observable behavior. See [Hegel attribution](LICENSE.hegel).
No external sampling library, other language engine or Hegel runtime is
required. See the [maintenance guide](MAINTENANCE.md) for tests and remaining limitations.

## Smallest positive binary64 probability

With seed 18296760638379153919, budget 10 and probability `5e-324`,
the first worker rounded the probability to zero in packed decimal
storage. The reference returned false with an **unforced** choice.
Both probabilities have a threshold of zero, but only exact zero skips
the random word. The worker now preserves the original probability for
observations and maps tiny positives to the least positive decimal in
the sampler. Its threshold is still zero and the word is consumed.
The [worker regression](Makefile) checks this distinction.

## Adjacent Boolean probabilities

Use seed 1543962 and budget one. The draw compares the word
`13029673296159342338` to an exclusive upper bound. With
`0.706340004723616`, the reference returns false. The next binary64
probability `0.7063400047236161` returns true. The initial COBOL worker
returned false twice because multiplying the second **decimal** by 2⁶⁴
and truncating gave `13029673296159341987`. The corresponding binary64
threshold is `13029673296159342592`.

The [sampler](aufheben.cpy) now normalizes the decimal coefficient, rounds
the binary significand to nearest with ties to even, and then computes
the unsigned threshold. The [tests](tests.cob) pin both decisions and
the threshold near 2⁻⁶⁴. With GnuCOBOL 3.2.0, all 32 decision probes,
64 endpoint probes and 32 fair-coin histories matched after this change.

## Tuple projection

The worker checks the compact program before writing any response.
It keeps the nesting delimiters in a draw plan and each leaf’s probability or
integer bounds in a separate table. Fresh draws use the scalar sampler,
keeping the same child stream across tuple boundaries. A nested regression
with seed 3 checks that forced flags do not advance the suffix.

## Span copies

[tuple-copy.cpy](tuple-copy.cpy) records spans in traversal order, using
the bracketed plan as the shape key. Scalar leaves each participate in
a generator group and a primitive group. Candidate spans must begin
with matching probabilities or integer bounds. Beginning after ten valid
callbacks, the parent stream attempts up to five copies per fresh case.
The worker skips previously seen tapes and restores forced endpoints
when consuming a proposal. The [native test driver](tuple-check.sh)
compares callbacks 11 and 32 for three shapes in one worker process.

The scheduler uses the same multiply-high index sampler as the integer
generator. It follows the local [Prolog product implementation](../prolog/products.pl)
and runs entirely in COBOL.
Boolean and integer leaves use distinct shape labels. A copy can move
an interior integer into a different interval. The worker checks for
duplicate proposals before restoring incompatible values. It starts
at zero clamped to the destination interval and takes the first allowed
step, preferring +1 over −1. A singleton interval keeps its only value.

With hegeltest 0.6.1 and libhegel 0.53.8, the worker matched all 192
copy histories at budget 24 and 96 flat, grouped and nested block
histories at budgets 11 through 32. It also matched all 128 mixed
block histories with positive, negative, reversed and nested fields.

## Replaying one integer

[Recording storage](recordings-data.cpy) and [replay procedures](recordings.cpy)
provide a standalone copybook API. COBOL decodes base64, walks the declared
V1 records, converts signed bytes to decimal groups of nine digits and
returns just the consumed choice. System zlib decompresses the first stream.
The current build uses the 64-bit Linux zlib ABI.

[deflate.cpy](deflate.cpy) builds the outgoing recording entirely in
COBOL with [bounded working storage](deflate-data.cpy). It follows
[the Python encoder](../python/hegel/short_deflate.py) and miniz_oxide
0.8.9 ([license](LICENSE.miniz)). The writer searches three-byte hash
chains, tries a longer match one byte ahead, and emits a zlib stream
with an Adler-32 checksum. It uses fixed codes for 9–47 bytes and dynamic
codes for 48–16,384. It redistributes codes longer than 15 bits for data
or seven bits for the header in miniz_oxide frequency and symbol order.
It keeps the raw body on a tie and for bodies above 16,384 bytes. Larger
recordings can differ from the reference.

The copybooks accept 16,384 base64 characters, 1 MiB of decoded data,
1,536 bytes for the first integer, 4,096 characters per decimal bound
and 100 nested clones. The JSON worker has a separate 32,767-character
line limit. Scalar replay accepts an affine input of up to 20 characters,
with up to 512 digits per coefficient plus optional minus signs. The
separate public `ah-project` paragraph retains its 18-digit coefficients
and 37-digit result.

## Integer list replay

`rec-replay-list` uses the scalar decoder and encoder. Set `rec-list-size`
to a count from zero through 128 and supply signed 32-bit decimal bounds.
It checks each consumed integer, accumulates `rec-list-sum` in a signed
22-digit packed field and returns the consumed choices in `rec-canonical`. Check
`rec-ok` before reading these results. The parser checks the structure
of all declared records, including the unused suffix. A request for more
integers than the tape contains fails.

For variable lengths, set `rec-list-min` and `rec-list-max` in the same
range and perform `rec-replay-bounded-list`. The number of readings consumed
is returned in `rec-list-size`. Before the minimum, any well-formed record
can occupy a forced continuation slot. Ordinary slots must be Boolean.
At the maximum, the stop is forced even when its slot is absent.
The worker calls `rec-replay-wide-list` for signed 64-bit bounds with the
same length limits. Both older entries keep their signed 32-bit checks.
Each rec-element now has space for 20 characters. Recompile copybook
users after the layout change. On replay the worker checks parity and
divisibility of the consumed sum before applying the failure window.

The largest list has 257 choices and a 1,542-byte body when each integer
uses four bytes. The writer stores both significant bytes of the count
in little-endian order and compresses the body in one block.
`rec-probability` rounds the quotient and subtraction separately to match
the two binary64 operations used by the reference.

The JSON worker accepts a `list` with either equal or distinct length bounds.
The sum must reach `fail_at` and, when present, stay at or below
`fail_through` to report a failure. The callback returns one list draw
and a flat sequence of choices. Only variable lengths include Boolean
markers. List generation and list shrinking remain open.

## Mapped integer choices

The public `ah-project` paragraph computes `ah-value * ah-map-scale +
ah-map-offset` in packed decimal. It leaves the raw integer and random
stream intact. Scalar generation accepts 18 decimal characters per coefficient
including signs. Nested tuples keep the smaller raw range described below. Large projected values use tagged decimal encoding.

The worker gives each affine map a span containing one integer span.
The layout marker `AI` distinguishes it from a plain `I` when grouping
tuple shapes. The inner `I` still participates in the same generator
and primitive groups as plain integers. A zero multiplier can hide
differences between draws. The seen cache compares raw choices so
those differences still affect later copy attempts.

## Counted replay

`rec-replay-counted` reads a count followed by up to 1,024 integer readings.
The maximum can reach 2³¹ − 1 even for a count of zero. The lower
bound is zero. Sized replay divides the maximum by the count when
positive. The returned recording drops spare choices. A missing reading
or a value outside its share invalidates the replay.

The worker checks `fail_at` and optional `fail_through` against the count.
A changed threshold can produce a passing event. Removing the predicate
invalidates the replay, including for scalar and affine programs (F268).
The [counted replay campaigns](../../properties/README.md#can-a-short-recording-outlive-the-generation-limit)
cover bound changes and truncated recordings.

## Replay by total

The [total example](MAINTENANCE.md#does-the-count-belong-in-the-total) uses
`counted-sum` to replay a saved packet. The count still sets the number of readings
and any shared bound. Only the consumed readings contribute to the
total. Switching predicates leaves the choices and saved prefix intact.

The [recordings copybook](recordings.cpy) accumulates the readings in
`rec-list-sum`, a signed packed decimal. `rec-check-counted` uses the
count by default. Set `rec-by-total` to 1 for the sum. The worker
accepts positive divisors up to 18 digits. The [native checks](recording-tests.cob)
cover an empty sample, filter rejection and a total of 4,294,967,294.

## Generate by total

The [meter example](MAINTENANCE.md#why-does-sharing-the-limit-change-the-result)
uses `counted-sum` with explicit `shrink: false`, `lo: 0`, a maximum
from 1 through 10 and a budget from 1 through 24. Supply `fail_at` and
optionally `fail_through` for an inclusive window. A `multiple_of`
filter applies to the sum before checking that window. Rejected samples
consume randomness and leave the budget unchanged. The first failure
gets four unreported confirmations and a final observation with the
original choices.

With `shrink: true` and `fail_at: 0`, the worker accepts maxima from
0 through 65. The [empty packet](examples/README.md#when-does-an-empty-packet-fail)
remains a failure. Five confirmations precede shrinking. Each complete
attempt checks the sum again. Incomplete packets report an interruption.

For [one positive reading](MAINTENANCE.md#why-keep-one-reading), use
`fail_at: 1`, no filter and a maximum from 1 through 10. The first
failing packet must start with a positive reading. If it exceeds 1,
the search lowers it to 1 and tries longer packets in two rounds.
Removing the count also produces two interrupted probes unless the
first reading equals the original count. Each complete packet rechecks
`fail_through`. A leading zero and higher failure thresholds remain
unsupported for positive-sum shrinking.

## Counted generation

The [native sampler](counted.cpy) draws a count from zero through the
maximum, then one integer per reading. Maxima through 65 are supported.
Use the counted copybooks with a budget of 1–1,000. The worker enforces
the filter cutoff. Direct callers must stop their loop within 101,500 attempts.
The [example](examples/read-meter.cob) checks that the sum stays within the shared budget.

After ten accepted cases, a fresh accepted sequence can supply up to five
copy proposals. Copies require matching bounds. The engine checks the
whole proposed sequence against its history before interpreting the new
count. It discards unused choices or draws missing values from the child
stream. The worker supports `multiple_of`, `even_only` and `suppress_filter`
for counted properties. It reports rejected callbacks and the filter health
check.

## Shrinking to an empty sample

For `fail_at = 0`, the worker applies the count filter before the optional
inclusive `fail_through` bound. It checks the original failure five more
times, tries individual and repeated values, then probes nearby counts.
An extension draws up to 16 readings from a fresh child stream. The
[worked example](examples/README.md#why-does-the-seventeenth-reading-go-missing)
shows the incomplete suffix and final recording.

## Shrinking to one reading

With `fail_at = 1`, the [one-reading example](examples/README.md#what-if-the-empty-sample-passes)
checks both the minimum and a repaired predicate. Generation supports
maxima from 1 to 10 without filters. An explicit `multiple_of = 1` is also
accepted. When the count grows, the reducer tries extensions with the
first reading held at zero. Shared bounds trigger additional one-reading
attempts. The original count and first value determine which duplicates
to skip.

## Shrinking to two readings

The [filter example](examples/README.md#can-a-filter-rule-out-every-failure) shows
how to reach a minimum of two with `fail_at = 1`. Setting `fail_at = 2`
works directly. For maxima up to 10, the reducer tracks previous
one-reading attempts separately from changes to each position of the
pair. When the shared limit changes, it redraws both readings on each
repair. If the filter excludes the whole failure window, generation
continues under the usual budget and health checks.

## Shrinking to three through ten readings

With a maximum up to ten, the first accepted count inside the failure
window determines the target length. The reducer tries shorter prefixes,
redraws missing readings, groups equal choices, then moves part of the
count into individual positions. It remembers each attempted prefix so
it can skip known results while still drawing fresh repairs when a
shared bound changes. The [four-reading example](examples/README.md#why-did-two-readings-change-together)
shows how an exact length affects the order of improvements.

A positive count minimum with a maximum above ten remains unsupported
for shrinking. Counted replay has its own larger limit.

## Signed scalar search

[Single-choice reduction](scalar.cpy) follows the independent
[C model](../c/scalar.inc) in native COBOL. The worker and the public
paragraph API share it and the [signed recorder](save-inputs.cpy).
Only the worker maps and filters the choice before judging it. The
cache indexes a raw choice by its distance from the lower bound.
One input allows any signed 64-bit interval containing at most 98,304
values. Multiple inputs still share an interval inside −32,768 through
65,535. Recompile callers after the copybook field size changes.
The reducer interleaves equal distances with positive first, reflects
negative-only intervals and runs productive passes first on the next
sweep. A fresh probe can fail without replacing the current best.
The observable result includes these attempts and the final raw tape.
This implementation does not generalize the pass schedule to multiple
coordinates, custom targets or unbounded integers.

## When the high endpoint is also a large constant

The [pinned sampler](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1072-L1101)
selects from a separate pool of large constants in wide intervals.
Its first positive member is 65535. Within the tuple domain this
can only be the upper endpoint. Narrow intervals already include the
endpoint once. In a wide interval, even a one-element pool consumes
an index draw. Skipping that draw changes the second tuple field.

The worker stores the current tuple and its donors in 32-bit slots,
with 256 bytes per remembered 64-slot tape. The property recorder
emits one through eight minimal signed bytes per input.

For scalar intervals the sampler offers powers of two and ten, factorials
and selected primorials with their neighbors. It merges duplicates only
within the pool being sampled. For a
[distribution window](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L366-L394)
narrower than 1e−13 it consumes two 64-bit words, low first, and checks
for an additional carry. For windows entirely above 2²⁰ or below −2²⁰,
[tail.cpy](tail.cpy) includes the endpoints of that region and keeps the
original CDF scale. It rounds intermediate probabilities to 53 significant
bits on a 2⁻⁶⁴ grid and caches the last pair of bounds. At magnitudes
of at least 2⁵² the worker takes the uniform shortcut only for spans
below 98,304. For large spans entirely beyond ±2⁵³ it rounds the
bounds and inverse draws to the spacing of binary64, then shrinks in
integer units. Decimal
logarithms and exponentials may still round differently near ties.

## Tuple replay

The native recording reader accepts a plan of 1 through 64 slots in
`rec-replay-product`. Set `rec-needed` and each `rec-kind` to I with
decimal bounds in `rec-minimum` and `rec-maximum`, B for an ordinary
Boolean, or 0 or 1 for a forced flag. Read `rec-element` and
`rec-canonical` only when `rec-ok` is 1. A forced slot consumes one
declared record when available. Every remaining ordinary slot still
requires a compatible stored choice. The reader validates the unused
suffix before encoding the consumed values.

The worker reuses the generation plan for nested products up to 32
levels, with raw integer bounds −32768 through 65535. It compares
projected values lexicographically at inclusive tuple bounds. A proper
prefix sorts first. The supported bounds use matching integer and
Boolean fields or end at a tuple boundary. See [maintenance](MAINTENANCE.md#tuple-replay-and-adjacent-flags).

The tuple worker evaluates affine leaves in [projection.cpy](projection.cpy).
It uses decimal columns with a signed carry and compares the canonical
result through rec-compare. Coefficients allow 512 digits plus a sign.
This leaves the public packed decimal map and raw draw range unchanged.

## Masked scalar distances

The JSON worker also accepts one-sided integer and affine spans through
2³⁷ when the endpoint closest to zero has magnitude below 2²⁰ or at
least 2⁵³. Intervals with intermediate endpoint magnitudes and intervals
crossing zero return errors once their cardinality exceeds 98,304. The public paragraph interface
retains its previous bounds. Recompile after the scalar data changes.
The reducer stores up to 98,304 distinct raw candidates with linear probing.
Exhaustion stops the process with a diagnostic. Decimal projection uses the
tuple arithmetic for signed coefficients with up to 512 digits each.
Generation uses signed 64-bit endpoints and affine replay allows a raw
decimal of at most 20 characters. Counted programs allow divisors up to 18 digits.
Scalar and affine programs and dependent replay compare decimal remainders for
positive divisors of up to 4,096 digits within the request size limit.

## Dependent interval replay

Set rec-low, rec-high and rec-blob, then perform rec-replay-dependent.
On success rec-ok is 1. The two rec-parent entries retain draw order.
The sorted interval in rec-inner-low and rec-inner-high constrains
rec-value, the third choice. The worker filters and tests that value.
rec-canonical records all three choices without an unused suffix.
Each consumed integer has the recording reader’s 1,536-byte limit.
The [decimal replay checks](../../properties/dependent_decimal.py)
exercise adjacent values, reversed parents and singleton intervals.
