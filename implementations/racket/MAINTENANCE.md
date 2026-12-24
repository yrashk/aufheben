# Maintenance

**From scratch.** This package introduces a new API.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

The engine reconstructs a run from a concrete program, a 64-bit seed and a
case budget. It uses Racket's standard libraries. It has no FFI bindings to
Hegel, subprocesses, seed lookup tables or fixture inputs. Python is needed
only for recording new reference observations.

## Callback failures

`check-property` returns `void` on success and raises an
`exn:fail:property` for a counterexample. The exception carries the
seed, callback arguments and a V1 blob. A shrinker supplies its final
recording. For generation-only failures the encoder walks the last
event’s primitive choice nodes. Encoding the callback arguments directly
would lose source integers, continuation flags and nested child streams.

`replay-property` takes a generator, predicate and blob. It checks the
entire tape before invoking the predicate and returns a final event with
`draws`, `choice_nodes` and `verdict`. The lower-level `replay` API still
permits unused suffixes. A blob records choices only. Keep the generator
definition alongside it because compatible changes to a mapping can alter
the visible arguments.

Run `racket callback-test.rkt` for shrinking, generation-only failures,
mapped inputs, dependent bounds, composites, clone schedules, malformed
recordings and changed predicates. The two README programs were also run
with their edits. The trip reported `(12 -2 0)`. Replaying the clock
recording returned `fail` with `remainder` and `pass` with `modulo`.

## Run independently

Tested with Racket CS 8.16 on 64-bit Linux. From this directory run

```sh
sh test.sh
```

The following checks can also run separately.

* `racket verify.rkt` validates the primary corpus without invoking the generator.
  It parses the choice tape, checks types, constraints, forced flags and list
  termination, recomputes verdicts, and decodes each final failure blob.
* `racket compare.rkt` regenerates every call, compares the complete ordered
  trace and result, and replays failures. It reports the first divergent
  zero-based run and call, including the program, seed and both events.
  Both commands accept a JSON filename, e.g. `racket compare.rkt ../../fixtures/extra.json`.
* `racket properties.rkt` needs no fixtures. It uses the engine to generate
  100 cases for each property, covering dependent bounds, booleans,
  list lengths and elements, tagged integers and blob round trips, singletons,
  deterministic runs, rejection, shrinking and replay. A deliberately false
  property must shrink to the integer 10.

| Frozen corpus | Seeds | Runs | Calls | Primitive choices | Shrink calls | Failures |
|---|---:|---:|---:|---:|---:|---:|
| fixtures.json | 6 | 54 | 1,784 | 4,219 | 472 | 18 |
| extra.json | 52 | 468 | 15,938 | 38,956 | 4,451 | 156 |
| regressions.json | 10 | 12 | 384 | 794 | 193 | 8 |

The primary seeds are 0, 1, 42, 65537, 2^63 and 2^64−1. The extended set
uses 2 through 20, 2026 and 32 reproducible pseudorandom u64s. Both sets
were used to refine this implementation and are regression suites.

## Differential testing

The full project includes differential.py, audit.py and historical reports.
See [the differential guide](../../properties/DIFFERENTIAL.md) for the campaign design, findings and commands. The Racket-only
distribution includes the reduced regression corpus so those cases can run offline.

## Recreate the reference

Recorded with CPython 3.12.14 on Linux x86-64 and the official hegeltest
0.6.1 wheel, which bundles libhegel 0.53.8. Use a clean profile.

```sh
cd ../../properties
python3.12 -m venv .venv
. .venv/bin/activate
python -m pip install -r requirements.txt
python -m unittest -v
python reference.py --check
python reference.py --extra ../fixtures/extra.json --check
```

Omit `--check` only to replace the selected corpus. The recorder sets
`HEGEL_EXPERIMENTAL_OBSERVABILITY_CHOICES=1` before running tests. It
checks both versions and fails if an observed call lacks a choice tape.
Generated values come from tc.draw because Python's observation.arguments
converts integers with magnitude at least 2^63 to floats.

## JSON contract v2

See the [shared fixture format](../../fixtures/README.md). The Racket
reader rejects noncanonical integer tags.

## Scope

Exact agreement is established for the recorded programs and seeds. This is
a subset of libhegel. The shrinking schedule specializes in positive integer
thresholds, negative failure windows and short, nonnegative list-sum failures. Other user predicates
can report an initial failure without shrinking. Use pure predicates.
The engine does not implement all upstream generators, arbitrary precision
sampling distributions, multiple failures, target search,
databases, flakiness handling or general-purpose replay. Its case budget and
phase behavior follow the pinned configuration. No claim is made about
every seed, other platforms or later releases.

Algorithms adapted from [Hegel](https://github.com/hegeldev/hegel/tree/frontends/python/0.6.1/libhegel/src/native)
under LICENSE.hegel. The positive-tail exponential reduction follows
SunPro's expm1 as distributed in libm 0.2.16, see LICENSE.expm1.

### Filtered characters

`(characters #:codec "ascii" #:min-codepoint 48 #:max-codepoint 57 #:exclude "3" #:include "a")`
generates one-character strings. Supported codecs are ASCII, Latin-1
and UTF-8. The sampler uses compact intervals, excludes surrogates and
preserves explicit gaps. Named Unicode categories remain open.

### Composite replay

`replay` now accepts tuple programs with mixed primitive choices. A strict
replay consumes exactly the supplied choices, checks types, bounds,
alphabet membership and forced values, and evaluates the predicate.
The [mixed replay checks](../../properties/README.md#mixed-primitive-replay)
exercise generated tuples, float width conversion and byte and scalar
lengths. The [nested float regression](https://yrashk.com/aufheben/findings.html#F52)
checks the distribution of the first field. General tuple shrinking
and broad replay of nested collections remain open.

## Cloned draws

```racket
(require "hegel.rkt")
(define plan
  (cloned-draws (integers 0 10)
                '((clone 0) (clone 0) (int 0) (int 2) (int 1))))
(check-property plan (lambda (root right left) (<= 0 (+ root right left) 30)))
```

Each clone receives the next number starting at 1. The plan executes a
fixed schedule, permitting nested clones and interleaved integer and Boolean
draws. The property receives values in draw order. Generation and explicit
replay preserve child choices and spans. Use
`(cloned-draws (integers 0 100) '((clone 0) (int 1)) #:shrink? #t)`
to shrink a single integer at the end of a chain. The flag also supports
two root siblings as in `'((clone 0) (clone 0) (int 2) (int 1))`.
A chain can end in two draws with identical bounds, including ranges
that exclude zero. For example, use
`(cloned-draws (integers -7 -3) '((clone 0) (int 1) (int 1)) #:shrink? #t)`.
An integer step can override the default bounds. For example,
`(cloned-draws (integers 0 10) '((clone 0) (int 1) (int 1 0 3)) #:shrink? #t)`
limits the second value to 0..3. Shrinking two different ranges in
one child requires both lower bounds to be zero. Siblings support
independent signed bounds. Longer sequences and concurrent callback
execution remain open. The repository test script
includes both frozen clone corpora.

The short DEFLATE encoder follows miniz_oxide 0.8.9 for single blocks
through 8,192 bytes. The header uses codes of at most seven bits.
Longer tapes use a library fallback. See [LICENSE.miniz](LICENSE.miniz).

### Repeated choices in required lists

The [larger minimum campaign](../../properties/README.md#required-list-elements-and-repeated-choices)
checks 88 generated programs and two reductions with three to five
required integers. All 90 traces, independent failure replays and
changed thresholds matched. The smallest examples include three
identical interruptions before the engine finishes shrinking.

### IP addresses and UUIDs

`(ipv4)` draws a dotted IPv4 address. `(ipv4 #xc0000200 24)` restricts
it to 192.0.2.0/24, including both endpoints. The network must be
canonical. `(ipv6)` and `(uuids #:version 4)` return 32 lowercase hex
digits. `(ipv6 #:mixed? #t)` can also return dotted IPv4 addresses.
UUID versions 1 through 5 set version and variant bits. The default
version zero leaves them unrestricted. Only unversioned draws allow
the nil branch with `(uuids #:allow-nil? #t)`.

The native [properties](properties.rkt) check a failing predicate,
a passing change and a missing final choice for each generator.
From `properties/`, this campaign matched 289 unshrunk failures,
including every IPv4 prefix length. It checks raw and compressed
envelopes and rejects truncated tapes. General address shrinking
remains open.

```bash
python address_replay.py reports/{lean-addresses,ipv4-prefixes}.json \
  --worker racket 'racket ../implementations/racket/worker.rkt' \
  --out /tmp/racket-address-replay.json
```

### Non-scalar text in replay suffixes

A V1 text field contains a count followed by that many little-endian
32-bit words. The decoder preserves a complete field with a surrogate
or an out-of-range value as opaque data. A callback can stop before
that field, but cannot consume it as Unicode text. A missing word still
invalidates the whole tape. At seed 1452225 the scalar replay matrix
matched all 1,296 probes, including 484 changed predicates.

## Floating-point generation

The raw choice is binary64. A width-32 draw
can return a different value after narrowing, including remapping finite
overflow into the binary32 range. The engine records both representations.
Use `compare.rkt` on `../../fixtures/oracle/floats.json` for exact replay.

## Dependent intervals

Racket CS 8.16, edition 2. Reran both README examples (64 trips and
64 clock checks). The suggested mistakes failed at (12 -2 0) and (-1).
Replaying AAEAAAAACgEAAAD/ failed with remainder and passed with modulo.
From the repository root, sh implementations/racket/test.sh passed.
The 15 exact comparisons include 763 runs, 26,554 calls and 220 failure
replays across overlapping suites. From this directory, racket worker-test.rkt
also checks the dependent value 2 between reversed endpoints 3 and 1,
a changed threshold on the same blob and an invalidated third choice.
The worker accepts passing dependent replays with an explicit threshold.
These checks cover the interval predicate, not arbitrary callback dependencies.

## Packet totals past the tenth valid case

Racket CS 8.16. Reran both edition 2 examples at 64 trials. The mistakes
failed at (12 -2 0) and (-1). AAEAAAAACgEAAAD/ failed with remainder and
passed with modulo. The public counted-sum runner now accepts maxima
0 through 65 with shrinking disabled and uses the requested positive
budget. The regression checks a maximum of 11 with 32 trials, including
replay after raising the threshold. Shrinking retains its existing
budget and predicate restrictions. Run sh implementations/racket/test.sh
from the repository root for the standalone corpus and native properties.

## Nested forced markers

Racket CS 8.16 passed sh implementations/racket/test.sh, including
the nested replacement and ordinary-marker negative controls. Both
edition 2 examples passed 64 trials. Their mutations failed at (12 -2 0)
and (-1). AAEAAAAACgEAAAD/ failed with remainder and passed with modulo.
A forced nested stop may replace a mismatched choice or complete a
tape. An ordinary stop still needs a Boolean. The regressions exercise
nested sequences and following siblings, leaving general type-changing
replay and reduction outside their scope.

## Signed singleton lists

Fixed lists of length one now use scalar reduction with list-shaped
callback draws. The regression checks all callbacks, reopens the
recording as a scalar and changes the list predicate. General signed
multi-element reduction remains open.

Racket CS 8.16 passed sh test.sh, including the standalone corpus,
worker and property checks. Both edition 2 examples passed. Removing
the absolute value failed on (12 -2 0). Using remainder failed at
offset -1. Replaying AAEAAAAACgEAAAD/ returned fail with remainder and
pass with modulo.

## Signed pair histories

The child pair search in shrink.rkt also handles two list elements.
For fixed pairs with equal bounds spanning zero, check interrupted
deletions, sign changes, redistribution and zero probes after either
coordinate changes. Variable lengths remain outside this evidence.

Racket 8.16 passed sh test.sh. Dropping abs failed at (12 -2 0).
Remainder failed at -1. AAEAAAAACgEAAAD/ failed with remainder and
passed with modulo.
Both edition 2 manual tasks passed before mutation.

## Signed pair pass order

Both edition 2 examples passed before mutation.
Racket 8.16 passed sh test.sh including the three pass-order checks.
Removing abs failed on (12 -2 0), and remainder failed at offset -1.
AAEAAAAACgEAAAD/ failed with remainder and passed with modulo.

The worker can expose a rejected callback on explicit replay with
`observe_rejection: true`. Ordinary failure replay still treats a
rejection as nonreproduction. The [pass-order law](../../properties/signed_pair_passes.py)
covers fixed homogeneous signed pairs. Nested pairs and changes in the
number of draws during an inspection remain outside this evidence.

## Forced Boolean replay

Racket CS 8.16. `sh test.sh` passed including worker tests, fixture comparisons and self-hosted properties. Both 64-case examples passed. Signed subtraction failed on (12 −2 0) and remainder on −1. Replaying AAEAAAAACgEAAAD/ failed then passed with modulo.

Seed 1497001 of `properties/forced_product.py` matched 80 replay requests, including edited integer slots and missing forced tails. The tuple window comparison covers nested integer and Boolean products. Mixed float and text ordering remains unverified.

### Signed endpoints and public floats

Racket CS 8.16. Ran the edition 2 trip and clock examples as temporary
sibling modules with `racket`. Each passed 64 cases. Removing the first
absolute value failed at (12 −2 0). Replacing modulo with remainder
shrank to −1. Replaying AAEAAAAACgEAAAD/ returned fail and then pass
with modulo restored. The bounded float variation ran for 64 cases.

Run `sh implementations/racket/test.sh` from the root. On this run the
15 corpus comparisons covered 763 runs, 26,554 calls and 220 failure
replays. The self-hosted false property shrank to 10. Before correction,
`racket callback-test.rkt` reported (−0.0 0.0 #t) on the saved overflow
pair. The corrected version returns (−0.0 −0.0 #t). The inverse predicate
fails on the same bytes. Tightening either signed bound rejects a raw
zero before the predicate. Restoring the bounds permits one callback.

From properties run `python check_racket_zeros.py` with pinned dependencies.
The [recheck](../../properties/README.md#racket-signed-endpoint-recheck)
preserves the earlier discrepancies. The public constructor exposes
closed bounds. Float shrinking, independent NaN and infinity options
and cross-platform payload behavior remain outside this result.

## Projected scalar float replay

Racket 8.16 CS, manual edition 2. Trip and clock passed. Signed subtraction failed at (12, −2, 0) and remainder failed at −1. Replaying AAEAAAAACgEAAAD/ changed from fail to pass after repair.
Run `sh test.sh` here. The corpus, callback, self-hosted and worker checks passed.

[Worker checks](../../properties/README.md#replaying-generated-winners) exercise 622 scalar float replays on this
path. The worker compares the projected callback with the numeric
failure window and preserves raw choice bits. A missing threshold
keeps unconditional replay. The worker still lacks exact generation
and shrinking across F507–510. Mixed tuple comparisons remain open.

## Float tuple replay

Racket 8.16 CS. Both edition 2 examples passed. Signed subtraction failed at (12, −2, 0) and remainder at −1. Tape AAEAAAAACgEAAAD/ changed from fail to pass after repair.
Run `sh test.sh` here. The corpus, callback, worker and self-hosted checks passed.

[Tuple comparisons](../../properties/README.md#float-tuple-replay-repairs) cover 496 replays per tested path.
The comparator stops at the first unequal field and propagates an unordered result through nested products. These checks do not establish general mixed tuple
generation or shrink parity.

## Scalar and singleton float replay

Racket 8.16 CS. Both edition 2 tasks passed. Signed subtraction failed at (12, −2, 0) and remainder at −1. Tape AAEAAAAACgEAAAD/ changed from fail to pass after repair.
Run `sh test.sh` here. The corpus, callback, worker and self-hosted checks passed.

[Replay checks](../../properties/README.md#scalar-and-singleton-repairs) cover 622 earlier outcomes and 336 new
steps per path. Wire programs now reject inexact binary32 endpoints before opening the interval, as the public constructor already did.
The wire protocol does not distinguish exception types on rejected
requests. Exact shrinking at the largest finite value remains open.
