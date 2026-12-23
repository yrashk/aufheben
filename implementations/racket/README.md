# Hegel bootstrap in pure Racket

## Generate an interval and replay a list

The first check draws two endpoints and a third value between them. The second
searches for a list whose sum reaches seven.

[Run independently](#run-independently)

```racket
#lang racket/base
(require "hegel.rkt")

(check-property (dependent -20 20)
                (lambda (a b x) (<= (min a b) x (max a b))))
(define p (hash-set (lists (integers 0 9) 0 6) 'fail_at 7))
(define-values (trace result) (run p 42))
(displayln result)
(displayln (replay p (hash-ref result 'blob)))
```

### What to expect

Run the file beside `hegel.rkt`. Compare the reported failure with the replay
at the end. The reduced list is `(7)`. Replay returns that same list.

---

**From scratch.** This package introduces a new API.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

The engine reconstructs a run from a concrete program, a 64-bit seed and a
case budget. It uses Racket's standard libraries. It has no FFI bindings to
Hegel, subprocesses, seed lookup tables or fixture inputs. Python is needed
only for recording new reference observations.

## Which draws change the next value?

Use `weighted-booleans` to choose the probability of true. Run this
example beside `hegel.rkt` and try changing the weight from zero to one.

```racket
#lang racket/base
(require "hegel.rkt")
(define pair (tuple (weighted-booleans 0) (booleans)))
(define-values (calls result) (run pair 2 11))
(for ([call calls]) (displayln (car (hash-ref call 'draws))))
```

The first column is always false at weight zero. The second is a fair
draw. In the first ten cases, the forced first field takes no random
word. From case eleven the engine can copy earlier choices. Both fields
belong to the same Boolean generator family, so their positions matter
even when the first value is forced. At weight zero the last row here
is `(#f #t)`.

## Which readings count toward the total?

Replay a packet that starts with the number of readings. Ask whether
the readings add up to exactly seven.

```racket
#lang racket/base
(require "hegel.rkt" "blob.rkt")
(define saved (failure-blob '(2 3 4 8)))
(define rule (counted-sum 8 #:sized? #t #:fail-at 7 #:fail-through 7))
(define event (replay rule saved))
(displayln (hash-ref event 'draws))
(displayln (hash-ref event 'verdict))
```

The output is `(2 3 4)` followed by `fail`. The first number asks for
two readings. Only 3 and 4 enter the sum. The spare 8 stays unread.
Change both thresholds to 8 to get `pass` on the same packet.

## Keep the first failing total

Try one basket with a limit of ten per item, then share the ten
across the basket. Disable shrinking to keep the original prices.

```racket
#lang racket/base
(require "hegel.rkt")
(for ([shared? '(#f #t)])
  (define rule (counted-sum 10 #:fail-at 13 #:sized? shared? #:shrink? #f))
  (define-values (events result) (run rule 275 1))
  (displayln result))
```

The first result contains `(3 7 3 3)`. The three prices sum to 13,
so the rule fails. The shared basket passes because its total cannot
exceed ten.

## Keep one price

A basket of free samples should cost zero. Seed 38 gives three prices,
1, 10 and 4. Keeping just the first item still breaks the rule.

```racket
#lang racket/base
(require "hegel.rkt")
(define rule (counted-sum 10 #:fail-at 1 #:shrink? #t))
(define-values (events result) (run rule 38 1))
(displayln (hash-ref result 'draws))
```

The result is `(1 1)`. One item costs one. Removing it
or changing its price to zero makes the check pass.

## Lower the first price

Run the [free sample check](#keep-one-price) again, changing seed
`38` to `275`. The prices are now 7, 3 and 3. The first reduction
leaves a single item priced at seven, recorded as `(1 7)`.
Changing the price to zero would make the basket free. The smallest
price that still breaks the rule is one.

## Shrink to an empty basket

Suppose a refund should have a negative total. Seed 275 gives three
prices, 7, 3 and 3. Even the empty basket breaks this rule because
its total is zero.

```racket
#lang racket/base
(require "hegel.rkt")
(define rule (counted-sum 10 #:fail-at 0 #:shrink? #t))
(define-values (events result) (run rule 275 1))
(displayln (hash-ref result 'draws))
```

The result is `(0)`, a zero count with no prices.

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

## Use the engine

The public functions live in hegel.rkt. random.rkt implements SplitMix64,
xoshiro256++, case substreams, Dirichlet sampling, boundary pools and a
piecewise integer distribution. engine.rkt handles draws and span mutation.
shrink.rkt implements the relevant shrink passes, including deletion,
integer minimization, redistribution, partial replays and random continuation.
blob.rkt supports raw and zlib-compressed integer, Boolean, float, byte and Unicode choices.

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

## Floating-point generation

Choose width 32 or 64. Bounds are inclusive by default. Set `lo_open`
or `hi_open` to move one representable step inward at that width.
Try this from the package directory.

```sh
echo '{"program":{"kind":"float","width":32,"lo":-0.0,"lo_open":true,"hi":1.401298464324817e-45},"seed":42,"budget":1}' | racket worker.rkt
```

Only the smallest positive binary32 number fits. Both zero signs are
excluded. Look for `36a0000000000000` in the callback, the binary64
encoding of that number.

The raw choice is binary64. A width-32 draw
can return a different value after narrowing, including remapping finite
overflow into the binary32 range. The engine records both representations.
Use `compare.rkt` on `../../fixtures/oracle/floats.json` for exact replay.

## Scope

Exact agreement is established for the recorded programs and seeds. This is
a subset of libhegel. The shrinking schedule specializes in positive integer
thresholds, negative failure windows and short, nonnegative list-sum failures. Other user predicates
can report an initial failure without shrinking. Use pure predicates.
The engine does not implement all upstream generators, arbitrary precision
sampling distributions, compressed blobs, multiple failures, target search,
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

## Will saving the same readings produce the same bytes?

The recording begins with a count, followed by that many readings.
Here the first and last readings match, but the writer has to look
back 8,171 bytes to find the first one.

Save this beside [blob.rkt](blob.rkt) and run it with Racket.

```racket
#lang racket/base
(require racket/list "blob.rkt")

(define readings
  (append '(65600) (make-list 14 1) (make-list 1008 128) '(65600)))
(define tape (cons (length readings) readings))
(define saved (failure-blob tape))
(displayln (list (length readings) (string-length saved)))
(displayln (equal? (blob-choices saved) tape))
(displayln (equal? (failure-blob (blob-choices saved)) saved))
```

Expect `(1024 88)` followed by two true values. The first check
recovers all the integers. The second checks the exact recording
after saving it again. The [native properties](properties.rkt)
also compare the full string against the pinned writer.
