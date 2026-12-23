# Clojure implementation notes


**From scratch.** Aufheben independently implements part of the API provided by [aphyr/hegel-clj at `6da98b8c`](https://github.com/aphyr/hegel-clj/tree/6da98b8c715140eab3d84114f5d5fed25f62abc5).

Clojure namespaces implement the public functions with a JVM-local stream, reducer and tape codec. The worker alone needs JSON support.

**Source evidence.** `upstream.sh` selects original test forms for a separate check. See the upstream EPL/GPL terms in the inventory. See the [Hegel license](LICENSE.hegel).

**Native entry point.** [`src/hegel_clj/core.clj`](src/hegel_clj/core.clj) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/7185b39e6e0a072eb9bf513d1d2e419082fdfed5).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/clojure.json).

**Scope.** The upstream suite also exercises APIs and Java classes outside this subset.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py clojure --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

## Short replay bodies

The [native writer](src/aufheben/short_deflate.clj) follows the single-block encoding of
miniz_oxide 0.8.9 ([license](LICENSE.miniz)). It uses fixed codes below
48 bytes and computes dynamic codes through 8,192 bytes. The three-byte
hash chain limits probes in groups of three and checks for a longer
match one byte ahead for lengths below 128. Native tests check exact
bytes for a 258-byte match and distances of 288 and 1,000 bytes.

The [long recording tests](test/aufheben/properties.clj) repeat a sequence
of 12 readings after 4,896 and 7,296 bytes. Both bodies are exactly
8,192 bytes long. These examples check DEFLATE distance codes 24 and 25
against the pinned writer and decode both results.

A list of 64 signed readings at seed 713414 exposed a second limit.
The table describing the compressed block needed an eight-bit code where
DEFLATE allows only seven. The writer now redistributes those lengths,
giving shorter codes to more frequent symbols. A reduced 31-reading
test checks the exact recording and decodes it back to the original values.
Bodies above 8,192 bytes still use the existing compressor. Exact output
there is unverified. See the [patterned replay checks](../../properties/README.md#patterned-replay-bodies).

## Clojure adapted

**Native adaptation.** This frontend retains code from
[aphyr/hegel-clj at `6da98b8c`](https://github.com/aphyr/hegel-clj/tree/6da98b8c715140eab3d84114f5d5fed25f62abc5).
See [Kyle Kingsbury's copyright and the changes](adapted/NOTICE)
and the [EPL-2.0 license](adapted/LICENSE).

The [adapted core](adapted/src/hegel_clj/core.clj) keeps the upstream
`test!`, `let` and `sample` forms. Generator recognition uses the Clojure
predicate. Draws, assumptions and final-phase checks use native case state.
The [clojure.test integration](adapted/src/hegel_clj/clojure_test.clj)
keeps report capture and origin selection and uses JVM AssertionError.
The two frontends share the [runner](src/aufheben/runner.clj), generators,
shrinker and tape. Differences between the two can expose frontend errors.
Agreement alone cannot independently validate their shared engine.

Run `python3 implementations/provenance.py clojure-adapted --diff` for the
source comparison. See the [separate upstream results](../../baselines/reports/clojure.json)
and [generated input comparison](../../baselines/samples/clojure.json).

## Positional collections and variable vectors

The shared generator namespace implements local extensions for
permutations, subsequences and finite dictionaries at 8ce11d6.
Both public macro paths use the [Clojure reducer](src/aufheben/shrink.clj)
at 3a056b8. Its search follows the [TypeScript list algorithm](../typescript/src/list-shrink.ts)
and reuses the Clojure scalar simplifier. Each proposal runs the property
with a candidate tape. Only the verifier reads fixtures.

The [variable list reducer](src/aufheben/shrink.clj) tracks progress after each pass.
Passes that shortened the list run first on the next sweep, followed
by passes that improved values and then by idle passes. Ties retain
their previous order. Moving a sum between positions has its own
priority, separate from lowering two values together. Fixed pairs
take a separate path because they have no continuation flags.

Both paths share [recursive generation](src/aufheben/recursion.clj)
and the [generator constructor](src/hegel_clj/generator.clj).
The target uses one unsigned 64-bit multiplication with a second draw
on carry. Completed branches update the estimate of children per branch.
The generator keeps choices and span boundaries from abandoned attempts,
halves the target on each retry and interrupts after nine unsuccessful
attempts. Replay reads the target from the tape and checks its bounds
before converting it to a JVM long for the shift.

## Counted integer draws

Both local entry points add `draw-counted!` and pass their own `draw!`
into the [shared implementation](src/aufheben/counted.clj). The entry
records the maximum and sizing rule on the active test case. Reduction
re-enters the property to find the first failing count. Short probes
can exhaust the supplied prefix or draw a bounded suffix from a fresh
stream. The algorithm follows the counted passes in
[the Go port](../go/counted.go) and [the Python port](../python/hegel/counted.py).
The adapted upstream macros are unchanged.

The shared generator namespace builds JVM address and UUID objects from
raw fields. The network order follows Hegel special.rs under
[MIT](LICENSE.hegel). Separate component draws carry no mutation spans.
The worker alone renders network bytes and UUIDs in the comparison format.

[Whole-value sampling](src/aufheben/sized.clj) groups a byte array or
string into one choice. The ordered constants follow Hegel under the
[MIT license](LICENSE.hegel). Both frontends use the same JVM stream and
tape codec. The codec counts Unicode scalars and writes them as UTF-32LE.

The [floating-point sampler](src/aufheben/floats.clj) and raw choice codec
are shared with the adaptation. Both run on the JVM. The typed public
generators and the worker's widened projection are tested separately.

Both public APIs expose `clone!` as an Aufheben extension. Child state,
nested tape serialization, integer and pair reduction live in the
shared Clojure namespaces. The observation labels describe the pinned
oracle's primitive draws.

## Counted sums on replay

The worker uses the [native counted draw](MAINTENANCE.md#sum-the-two-prices)
and adds the consumed readings with exact integer arithmetic. The
`counted-sum` replay program applies the divisor and inclusive failure
interval to this total. It preserves the count and drops the spare
choices when writing the new recording. Filtered totals return an
error.

To [keep the first failure](MAINTENANCE.md#keep-the-first-failing-total), set
`shrink: false`, `lo = 0`, `hi` from 1 through 10 and a budget from 1
through 24. The first failing total triggers four confirmations and
a final replay of the same choices.

[Empty basket shrinking](MAINTENANCE.md#shrink-to-an-empty-basket) requires
`shrink: true`, `lo = 0`, `fail_at = 0` and an interval that includes
zero. With budgets 2 through 33, `hi` can range from 0 to 65. With
one random draw, the upper limit is 10.

[One retained price](MAINTENANCE.md#keep-one-price) covers `shrink: true`,
`fail_at = 1`, `lo = 0` and `hi` from 1 through 10. The first failing
packet must start with a positive price, and one must fail on its own.
[Lowering a larger price](MAINTENANCE.md#lower-the-first-price) restarts
the count probes with that price reduced to one. Deleting the original
count gives two interrupted reads unless it equals the first price.
A zero first price and higher failure thresholds remain unsupported.
