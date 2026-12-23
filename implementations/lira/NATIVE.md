# Lira implementation notes

**From scratch.** [hegel.fi](hegel.fi) contains the seed expansion,
xoshiro256++ step, child streams, parameter consumption and property loop.
[Fiat 399b140](https://github.com/yrashk/fiatasm/tree/399b140d5d638033cb9d6afc78ec586d60a855d4)
assembles the Lira source using its x86-64 and ELF object rules. Build
Fiat with `make` at the root of its checkout.

[worker.c](worker.c) provides the SysV entry point, floating-point devices
and JSON transport. The devices share proposal state within a single
thread. They never read the random state. No Rust core or other port is
linked. Other Fiat targets have not been tested.

For tuple runs, the JSON device supplies the tree in preorder and storage
for previous tapes. [worker.fi](worker.fi) groups identical subtrees by
arity and leaf type, selects donors, compares the first constraints and
copies a range of choices. The scheduler compares raw proposals with
previous tapes before restoring forced values and normalizing out-of-range
integers. Each tape uses one word per leaf. The JSON device enforces
the 64-field limit and allocates one extra tape for proposals.

[integer.fi](integer.fi) samples integer intervals within
−1024…1024. It builds the sorted landmark pool, consumes the child random
words and inverts the truncated CDF by bisecting half-integer boundaries.
The center is linear. The outer boundary constants follow the formula
beside `boundary`. The fixed-point representation uses 44 fractional
bits. It can round differently from the Rust floating-point calculation
for draws extremely close to a boundary. The scalar Boolean property
example still runs without JSON support.

## Replay a single integer

[replay.fi](replay.fi) reads every declared V1 record. Lira checks choice
types, nested lengths and legal bounds, extends unsigned legacy values,
removes redundant sign bytes and constructs the returned tape. It checks
the failure window after projection. The frame stack holds the outer list
and 100 nested clones. The consumed integer may occupy up to 4,096 bytes.
The JSON worker limits decoded recordings to 1 MiB.

[worker.c](worker.c) uses OpenSSL EVP for base64, zlib for decompression
and GMP for integer import, comparison, decimal conversion and affine
arithmetic. These devices are single-threaded. The [test driver](replay_test.c)
substitutes small integer operations and calls the assembled object without
those libraries or JSON. Replay does not extend generation bounds or add
general shrinking.

## Mapped integers

The JSON device adds an outer map label to the integer and primitive
spans and passes signed 32-bit scales and offsets. [Lira](worker.fi)
writes the unmodified choice to the history before applying the formula
in 64-bit registers. The device receives both values. The existing
sampling limits apply to the input interval.

[pack.fi](pack.fi) implements the short V1 writer in Lira. Its matching,
code lengths, bit ordering and Adler-32 checksum follow the single-block
algorithm in [miniz_oxide 0.8.9](LICENSE.miniz) via Aufheben's
[Python port](../python/hegel/short_deflate.py). The C transport provides
150,000 zeroed scratch bytes and the output buffer. It uses the raw envelope
when Lira returns zero. This includes ties, bodies outside 9–8,192 bytes
and literal or distance codes longer than 15 bits. Lira redistributes
header codes longer than seven bits. The independent
[test driver](pack_test.c) uses system zlib to read Lira's output.

## Integer list replay

[replay.fi](replay.fi) also consumes a fixed prefix of zero to 128
signed 32-bit integer records. The sum uses signed 64-bit arithmetic.
Lira checks the signed value of each consumed field, accumulates the
sum, tests an inclusive failure window and writes the consumed prefix.
The [transport](worker.c) accepts signed 64-bit thresholds and supplies
the [request layout](replay.h). The [direct tests](replay_test.c)
exercise both a valid unused choice and a type error at that position.
For variable lengths through 128, the Lira cursor consumes a slot for
each forced continuation and supplies the final forced stop at the
maximum. It validates unused records, including nested clones. It passes
twice the probability denominator to the JSON writer for conversion to
a floating-point value. List generation and shrinking remain open.

### Counted replay

[replay.fi](replay.fi) reads the leading count, checks the available
records and divides the shared maximum with Lira's unsigned division.
The count occupies one of 1,025 integer slots.
A zero-based maximum through 2³¹ − 1 permits up to 1,024 actual readings.
C translates the JSON fields and prints the constraints returned by
Lira. Run `make FIAT=/path/to/fiatasm test-replay` to exercise the
decoder directly.

[`counted.fi`](counted.fi) generates zero-based counts up to 65 with
budgets of 1–100 passes. Lira chooses the element bounds, copies spans,
checks divisibility and decides when to stop. C allocates history and
prints each completed tape through device 3. Run `make test-products`
for growth, shared bounds and a restrictive filter.

[`reduce.fi`](reduce.fi) handles counted failures whose failure interval
starts at zero. It records the five repeat callbacks, distinguishes
interrupted probes from rejections and limits endpoint extensions to 16
readings. Lira writes the final integers into the V1 envelope.
The device base64-encodes those bytes. [`replay.fi`](replay.fi) checks
divisibility once the requested readings have been consumed.

For positive failure thresholds, [`single.fi`](single.fi) rounds up to
the first count admitted by the divisor. It keeps a separate bit mask
for each position when one or two readings survive. For three through
ten, [`groups.fi`](groups.fi) shortens the tape, lowers equal readings
together and probes shorter prefixes before returning to the same
neighbor sweep. The largest supported `hi` for these thresholds is 10,
so each choice fits in four bits. A terminating nibble of 15 distinguishes
a completed tape from one with additional trailing zeros. Interrupted
probes check the consumed prefix against earlier tapes.

The C driver reserves space for 256 packed keys and an 88-byte envelope.
Lira handles all cache decisions, candidate selection and random repairs
when a change of count changes the reading bound. [`pack.fi`](pack.fi)
chooses the final representation before the device base64-encodes it.
Run `make test-products` for the simultaneous reduction and replay cases.

### Replay a total

For `counted-sum` the driver sets `list_request.sum_readings`.
[`replay.fi`](replay.fi) uses the count to choose the packet length,
adds only its readings to the accumulator and checks divisibility
before the inclusive failure interval. An empty packet contributes
zero. With at most 1,024 nonnegative signed 32-bit readings, the sum
fits in a signed 64-bit register. The direct [replay test](replay_test.c)
changes the predicate on the same packet and checks an unused suffix.

### Generate packet totals

[The reporter](reduce.fi) sums the readings before filtering, then
confirms a failing packet four times and encodes its original choices.
C passes the requested mode and prints the events.

For `shrink: false`, use a nonnegative `fail_at`, `lo = 0`,
`hi` from 1 through 10 and a budget from 1 through 24. Optional
`multiple_of` filters totals before testing the inclusive failure window.

With `shrink: true` and `fail_at = 0`, the empty packet always fails. After five confirmations, the counted reducer
checks each complete proposal against the sum and reports interrupted
proposals before filtering. The maximum count may reach 65 for budgets
above one. A single random case supports maxima through 10.

### Keep one unit

[The singleton sweep](single.fi) also supports
`fail_at = 1` when `hi` is 1 through 10, no filter excludes one and
the first failing packet starts with a positive reading. When that
reading exceeds one, the reducer tries it twice as a count without
drawing a suffix, unless it equals the initial count. It then accepts
`[1,1]` and sweeps twice, skipping cached singletons. A leading one
needs only one sweep. Other positive minima remain unsupported.

For intervals with at least 257 values the Lira worker chooses between
the four edge positions, the landmark pool and the continuous sampler.
The host evaluates gamma weights, cumulative floating-point cutoffs and
tail masses beyond the precomputed boundaries. The standalone Boolean
runner keeps its original device interface. Scalar divisibility, rejection
counts, early health checks and the exhaustion decision run in Lira.
