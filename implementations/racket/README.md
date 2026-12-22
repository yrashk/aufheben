# Hegel bootstrap in pure Racket

The engine reconstructs a run from a concrete program, a 64-bit seed and a
case budget. It uses Racket's standard libraries. It has no FFI bindings to
Hegel, subprocesses, seed lookup tables or fixture inputs. Python is needed
only for recording new reference observations.

## Run independently

Tested with Racket CS 8.16 on 64-bit Linux. From this directory run

```sh
sh ../../test.sh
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

All integers with magnitude at least 2^63, including seeds, use the core's
tagged pair `["integer","9223372036854775809"]`. Smaller integers are JSON
numbers. Parse these exactly too, since even untagged values can exceed 2^53.
The Racket reader rejects noncanonical tags. Version 1 used decimal seed
strings and did not record choices.

Each run has a program, seed, trace and result. Use the top-level settings.
Only generation and shrinking are enabled, with the database off and a
32-case budget. Rejections do not consume a valid case. Programs cover
booleans, singleton and bounded integers including the full signed 64-bit
range, dependent integers and lists. The dependent program draws a and b,
then draws between them inclusively. List lengths and element bounds are
inclusive. With even_only, odd values are rejected first. With fail_at,
an integer or list sum at or above the threshold fails.

Each trace entry records phase, completed top-level draws, verdict and
choice_nodes. Fixed-length lists draw integers directly. An empty fixed list uses no choices.
Variable-length list tapes alternate continuation booleans and integers and
end with false. Interrupted attempts can have a partial tape with no completed
draw. Shrink callbacks also supply accepted. The reference performs five
unreported confirmations per failure. These have null choice_nodes because
no callback fires. An empty array would indicate an observed empty tape.
The final failure includes its minimized draws and base64 reproduction blob.

## Floating-point generation

The standalone float programs use width 32 or 64 and either no endpoints
or two small integer endpoints. The raw choice is binary64. A width-32 draw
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
lengths. The [nested float regression](../../FINDINGS.md#f52-racket-used-integer-weights-for-nested-floats)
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
through 128 bytes, with a library fallback for exceptional length tables
and longer tapes. See [LICENSE.miniz](LICENSE.miniz).
