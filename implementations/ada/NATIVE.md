# Ada implementation notes

**From scratch.** There is no upstream Ada binding involved. The public
[`Hegel` package](hegel.ads), dependent mutation logic and worker are written in Ada.
The sampler follows the algorithms in Aufheben's Go implementation and
the pinned Hegel behavior. [Hegel's MIT notice](LICENSE.hegel) is retained.
GNAT's runtime and the system math library provide containers and
elementary functions. No Rust library, other language worker or fixture
lookup participates at runtime.

`Hegel.Check` returns the first false verdict. The
[recording overload](hegel-recordings.ads) captures integer and Boolean
draws, shrinks a false callback by coordinate and replays V1 recordings.
See the [callback tests](property_tests.adb) for coverage. `Hegel.Dependents.Generate` specializes copying to the
three-draw dependent interval. Arbitrary user callbacks do not receive
structural mutations. The scalar sampler accepts signed 128-bit bounds.
It uses unsigned arithmetic for the interval width and a two-word product
when both floating-point endpoints coincide. Wider generation, general
composite generators, general failing predicates,
standalone corpus verification and structural callback shrinking remain open. The wire reader
handles the generated protocol's ASCII keys and decimal integers.

The inverse-CDF tail uses the [SunPro reduction](LICENSE.expm1) to keep
integer sampling stable across system math libraries. The test suite
includes the 39th case from the Free Pascal tail reduction.

Weighted Boolean choices compare the entire unsigned word to the
truncated product of the binary64 probability and 2⁶⁴. The native tests
check a transition between two adjacent probabilities and verify that
drawing at both forced endpoints leaves the next draw unchanged.

The worker traverses mixed Boolean and integer products left to right in one case. It
rebuilds tuple nesting in the draw and flattens choice nodes without
omitting forced values. The [product scheduler](hegel-products.adb)
groups spans by shape before comparing the leading constraints of a
selected pair. It checks raw proposals against previously consumed tapes,
then starts a child stream and restores forced choices. An out-of-range
integer takes the first alternative to the shrink target, moving up
when possible and down otherwise. Singleton ranges stay fixed. Five proposals
may follow each fresh callback starting with the tenth.

[Hegel.Recordings](hegel-recordings.adb) reads one integer or a list of integers from a V1
recording and validates the remaining declared records through 100 nested
clones. The worker can apply an affine map while retaining the raw choice.
`Replay_Decimal` converts signed bytes directly to decimal and compares
signed strings. GNAT 14 limits big integers to 201 limbs. The typed
`Replay_Integer` convenience API and affine maps retain that runtime limit. System
zlib supplies only decompression and checksum validation. The tape limit
is 1 MiB after decoding and each consumed integer can use up to 4,096 bytes.

The [Ada writer](hegel-recordings-short_envelope.adb) follows the
[Python encoder](../python/hegel/short_deflate.py) and miniz_oxide 0.8.9
([license](LICENSE.miniz)). It searches three-byte hash chains with lazy
lookahead, uses fixed Huffman codes for 9–47 body bytes and builds dynamic
tables for 48–16,384. Ada computes the Adler-32 checksum and selects the
compressed envelope only when it is shorter. Larger bodies stay raw,
which can change the exact recording relative to Rust.

The [31-item test](tests.adb) for F258 replays a signed list and compares
the saved bytes. Its original Huffman tree needs an eight-bit header code.
Ada now redistributes the lengths to fit seven bits. The two
[signed-list batches](../../properties/README.md#replay-signed-lists-across-a-compression-boundary)
each matched 171 requests, including changed thresholds and unread suffixes.

## Integer list replay

Call `Replay_List` with a single size for a fixed prefix, or supply
`Minimum` and `Maximum`. The result's `Size` counts consumed readings.
The [reader](hegel-recordings.adb) returns decimal strings.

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

`Replay_Counted` reads a count followed by up to 1,024 integer readings.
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

The [recordings package](hegel-recordings.ads) exposes `Counted_Total`
and `Counted_Fails`. The latter uses the count by default. Pass
`By_Total => True` to apply filters and thresholds to the total.
The [native checks](tests.adb) cover an empty sample, filter rejection
and a total of 4,294,967,294.

## Generate by total

The [meter example](examples/README.md#why-does-sharing-the-limit-change-the-result)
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

The [native sampler](hegel-counted.adb) draws a count from zero through the
maximum, then one integer per reading. Maxima through 65 are supported.
Pass a positive budget and a callback to `Hegel.Counted.Generate`.
The [example](examples/read_meter.adb) checks that the sum stays within the shared budget.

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

### Scalar failure windows

[Scalar_Windows](scalar_windows.adb) searches signed 128-bit choices in
Ada. It follows the pass schedule in this repository's C scalar reducer,
using Ada ordered maps for cached verdicts and big integers for distances.
The worker tests parity, divisibility and inclusive windows on the affine
image. Save_Integer records the reduced raw draw. Unmapped decimal replay
can exceed the arithmetic limit of the compiler. Affine images and filter
arithmetic remain subject to that limit. See [maintenance](MAINTENANCE.md)
for reproduction and unsupported settings.

## Forced replay in tuple callbacks

During explicit reproduction, a Boolean with probability zero or one
replaces one choice or fills the next missing slot. Ordinary draws still
check the recorded type and value. Replay saves the consumed prefix.
The tuple worker applies maps with GNAT big integers to signed 128-bit
source choices. It compares Boolean and integer fields recursively,
including proper prefixes inside nested tuples. See the
[replay law](../../properties/inner_prefix.py).

The function overload of [Hegel.Dependents.Generate](hegel-dependents.ads)
takes a Boolean callback. False discards the triple. Every executed
triple enters the duplicate cache. Only a valid fresh triple may start
the five copy attempts after ten passes. The procedure overload retains
its original behavior by accepting all visits. The worker applies the
predicate to the third value and uses the decimal recording reader to
check that value against both replayed endpoints.

[Dependent replay](../../properties/dependent_gate.py) checks parity
and divisibility on the third choice before the assertion. With
`observe_rejection: true` a rejected callback returns the consumed
prefix and all three choice nodes. Ordinary failure replay still
reports an error on rejection.
