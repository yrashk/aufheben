# Testing beyond the original fixtures

The first campaign found 32 mismatches in 320 generated cases. The original
522-run suite had passed because its nine programs did not cover these paths.

## Run a fresh campaign

From the properties directory, activate the Python environment described
in README.md. The oracle uses hegeltest 0.6.1 and libhegel 0.53.8.
Choose a worker from the [implementation list](../README.md#native-implementations).
Pass its command last. For example, using the standalone Python worker:

```sh
python differential.py --cases 64 --out campaign.json --worker python -S ../implementations/python/worker.py
python differential.py --seed 5268510601018053739 --cases 64 --out repeat.json --worker python -S ../implementations/python/worker.py
python differential.py --family sum --family list --cases 100 --out lists.json --worker python -S ../implementations/python/worker.py
```

Historical commands without `--worker` use Racket for reproducibility.
Only the pinned oracle supplies expected results.

The first command picks a fresh 64-bit campaign seed. The second fixes
the seed for repeatability. The third targets two families. Each family gets the
specified number of cases. A nonzero exit reports differences or a harness
error. Hegel can spend several minutes shrinking a failure. The report is
updated after each completed family. Use a new output path to keep old data.

The outer Hegel run constructs concrete programs and 64-bit seed draws.
A per-family XOR mask derived from the campaign seed spreads frequent edge
draws across campaigns. Hegel shrinks the underlying draw, so a reduced
case can still have a numerically large seed. Python reads report integers
exactly. Use the tagged v2 export for cross-language fixture exchange.

The original campaign varied programs within eight families. These include booleans, bounded
and wide integers, dependent bounds, fixed and variable integer lists,
integer thresholds with and without an even-only assumption, and list-sum
thresholds. The sum program uses elements from 0 to an upper bound of 1–10,
a length cap of 1–6 and a threshold from 1 to that upper bound. The inner
budget remains 32. This grammar does not generate arbitrary user functions.

The reference and candidate run independently. The selected worker receives
only a program, seed and budget. The Python comparator checks JSON types,
ordered events, complete choice metadata, shrink decisions, final draws and
failure blobs. Identical inputs are memoized within a campaign. This tests
equivalence for deterministic runs and does not measure flakiness.

When a batch differs, the harness reruns the outer generator separately
for each first-difference category in that family. Hegel shrinks the program
parameters and seed draw while preserving that category. Each finding gives
the first failing input, a reduced witness, the first divergent field and
its values. A category can cover several underlying causes. Witnesses are
representatives and are not guaranteed globally minimal.

## Evidence and regression checks

| Report in reports/ | Generated | Mismatches at discovery | Reduced witnesses |
|---|---:|---:|---:|
| baseline.json | 320 | 32 | 7 |
| validation.json | 600 | 1 | 1 |
| holdout.json | 800 | 3 | 2 |
| final-check.json | 480 | 0 | 0 |
| independent.json | 512 | 2 | 2 |
| unseen.json | 512 | 0 | 0 |

These are historical observations from successive revisions. Only unseen.json
was generated after the final engine correction. It covered 469 distinct seeds.
Across the six batches, 2,937 distinct seeds were disjoint from the old fixture
seeds, with no overlap between batches. The corrected engine matched every
saved input and witness. reports/audit.json counts 3,208 distinct comparisons
after deduplication across the inputs and witnesses.

* The fixed list containing just zero requires one integer node. The old
  engine inserted continuation booleans. Empty fixed lists now stop after
  the first execution.
* For a failing integer in [-14,14] with threshold 13, Rust tried 5 when
  Racket tried 9. Integer minimization now repeats productive passes and
  tests prime factors. List shrinking respects forced end markers, tracks
  changed positions, and bisects before redistributing values.
* For [1,1,1] with a failing sum of 3, Rust tried [1,0,0] before [1].
  The duplicate reducer now tries leaving out each member of a stalled group.
* At a bound of 2^62, a rounded logarithm affected large draws. The sampler
  now extracts the binary exponent before computing the mantissa logarithm.

```sh
python differential.py --replay reports/baseline.json --export reduced.json
python differential.py --replay-all reports/unseen.json
python audit.py
sh ../test.sh
```

The audit reruns all historical inputs and reduced witnesses. It writes
reports/audit.json and refreshes regressions.json only on a clean comparison.
The standalone Racket suite checks the original two corpora and these reduced
cases. The negative control below should exit with status 1. It corrupts a
forced flag in the comparator copy when the integer upper bound is at least 5.
The recorded example reduced from upper bound 39 and threshold 34 to upper
bound 5 and threshold 1. This synthetic report is excluded from the audit.

```sh
python differential.py --control --family threshold --seed 2345 --cases 24 --out injected.json
```

## Composed generators

The current default includes eight additional families. Use
`python differential.py --extended --cases 50 --out fresh.json` to focus
on these. Flags and palette generate boolean and sampled sequences.
Product builds heterogeneous tuples. Branch chooses a leaf, tuple or
sequence. Records and nested vary the structure on both sides of collection
boundaries. Mapped and mapped-even apply an affine function to the integer
before evaluating the threshold and optional rejection. These latter
families compare the shrink trace in primitive space, mapped return values
and the raw failure blob. Composite tuples and lists are JSON arrays.
The original audit remains pinned to the original eight families.

Run `python composition.py --check` to regenerate the standalone sample from
the stored campaign inputs. To replay all 400 cases, use
`python differential.py --replay-all reports/composition.json`.

## Variable budgets

Run `python differential.py --vary-budget --cases 60 --out campaign.json`
to have Hegel draw an inner budget per program. The outer count applies
to each family. The budget travels with each input through reduction,
replay and export. Older inputs use the pinned default of 32.
`python budgets.py --check` reconstructs one frozen example per budget
from the committed campaign. Use Racket's compare.rkt for these mixed
corpora, which use the oracle-values-1 schema with per-run overrides.

## Floating-point traces

Run `python differential.py --family float32 --family float64 --cases 500 --out fresh.json`.
Each program has either no bounds or a generated pair of integer bounds.
The raw choice uses a JSON float for ordinary finite numbers. The recorder
extends Hegel's nonfinite tag `["float", bits]` to negative zero, since
some readers discard the sign. Large unsigned bit patterns use the usual
integer wrapper. The returned draw is `["f64", hex]` with 16 digits,
including for binary32 results promoted to Python floats. Compare the two
fields independently. A finite binary64 choice can overflow binary32 and
trigger a second mapping based on its mantissa.

## Rejection, exhaustion and failure windows

The default campaign covers 90 families. Sparse and exhausted use a
`multiple_of` assumption after a draw. Discard rejects inside a generator,
leaving partial choices and no completed draw. The pinned runner reports
`filter_too_much` at 50 invalid attempts while fewer than 10 valid cases
have completed. A program can set `suppress_filter` to disable that check.
With no valid cases, the independent invalid budget then ends the run at
459 attempts with `unsatisfiable`.

Window fails between inclusive `fail_at` and `fail_through` bounds.
Divisible combines an assumption with a threshold. The original
[divisible campaign](reports/divisible-before.json) found 17 divergences in
100 inputs. Hegel reduced one example to [-16, 16], multiples of 4,
threshold 9. At call 29 Rust tried 6 while Racket tried -12. Restarting
bisection after a productive pass fixed the ordering. Run
`python differential.py --replay-all reports/divisible-before.json`
and `python outcomes.py --check` to verify this regression.

## Recursive trees

`python differential.py --family tree --cases 300 --vary-budget --out fresh.json`
generates binary trees of integer leaves. Compare the entire choice tape,
including the large-target decision, optional uniform leaf target, branch
probabilities and forced terminal draws. A failed attempt can leave choices
behind even though its subtree is discarded. Nested spans can contain one
another, so mutating a subtree may copy its parent into it.

## Integer windows at powers of two

The integer-edges family samples a sign, a power of two from 2^8 to 2^63,
an inclusive width and a position within the window. This crosses both the
255/256 sampler switch and the loss of unit precision in binary64. The
[original campaign](reports/integer-edges-before.json) exposed a shared
fallback error. The reduced one-call witness uses two adjacent negative
integers starting at -2^52. When the CDF interval is narrower than 1e-13,
the reference samples an inclusive i128 range, consuming two 64-bit words
in little-endian order. Scaling one binary64 draw changed the value and
the stream position.

```sh
python differential.py --replay reports/integer-edges-before.json --export ../fixtures/oracle/integer-edges.json
python differential.py --replay-all reports/integer-edges-before.json
python differential.py --replay-all reports/integer-edges.json
python differential.py --family integer-edges --vary-budget --cases 500 --out fresh.json
```

The Unicode index carry witness can be regenerated with
`python differential.py --replay reports/nim-strings.json --export ../fixtures/oracle/unicode-index.json`.
Use `--replay-all reports/unicode-index.json` for the independent follow-up.

## Dependent integer windows

`dependent-edges` extends the power-of-two ranges to three consecutive
draws. The first two determine the bounds of the last draw. This tests
stream position after a uniform fallback, duplicate endpoints and dynamic
constraints during mutation. For all dependent programs the oracle checks
the returned values against the choice tape and independently reconstructs
the expected bounds. A negative control corrupts the final upper bound.

```sh
python dependent_edges.py --check
python differential.py --replay-all reports/dependent-edges.json
python differential.py --family dependent-edges --cases 400 --vary-budget --out fresh.json
```

## Unsigned 64-bit draws

The `unsigned64` family places windows around the sign bit, 10^19 and
the unsigned maximum. It also draws across the full range. This exercises
both compact and tagged bounds, the curated pool, the two-word uniform
fallback and the returned integer. The standalone check compares
each returned integer with its node before JSON serialization.

```sh
python unsigned64.py --check
python differential.py --replay-all reports/unsigned64.json
python differential.py --family unsigned64 --vary-budget --cases 250 --out fresh.json
```

## IPv4 addresses

The IPv4 generator either chooses a network (prefix length 0 through 32)
or draws an unrestricted address. Unrestricted draws select four octets
or an offset within one of 24 special-purpose networks. These integer
choices belong to the address span. Adding a separate mutation span per
octet caused 53 differences in the first 240 cases. Hegel reduced one to
seed 8973656808707837584 with an 11-call budget. The last draw must be
`10.233.120.233`.

```sh
python differential.py --replay reports/ipv4-before.json
python differential.py --replay-all reports/ipv4-before.json
python differential.py --replay-all reports/ipv4.json
python differential.py --family ipv4 --cases 400 --vary-budget --out fresh.json
```

## IPv6 and mixed address families

The IPv6 program either requests version six directly or lets Hegel
choose the version for each example. IPv6 results use 32 lowercase hex
digits in network byte order to preserve IPv4-mapped IPv6 addresses.
Unrestricted addresses consist of two unsigned 64-bit draws. The
special-purpose branch selects one of 20 networks and draws an offset
of up to 121 bits. The semantic test checks word order and the host
mask independently of the ports' network tables.

```sh
python -m unittest test_oracle.OracleProperties.test_ipv6_offset_and_word_order
python differential.py --replay-all reports/ipv6.json
python differential.py --family ipv6 --cases 500 --vary-budget --out fresh.json
```

## UUIDs

The portable program uses version 0 for an unspecified version, or 1–5
for a requested version. Only unspecified versions may set allow_nil.
When enabled, a separate 0.1 boolean can terminate the draw at nil.
Otherwise two unsigned 64-bit choices supply the high and low words.
The trace preserves these words before any edits. The result is 32
lowercase hexadecimal digits. An unversioned zero becomes one, while
versioned draws overwrite the version nibble and two variant bits.

```sh
python -m unittest test_oracle.OracleProperties.test_uuid_fields_and_nil_branch
python differential.py --replay-all reports/uuid.json
python differential.py --family uuid --cases 500 --vary-budget --out fresh.json
```

## Bounds beyond signed 128 bits

Use the opt-in bigint family for intervals around positive and negative
powers of two from 2^128 through 2^1024, including singleton, adjacent,
full-width, asymmetric and zero-crossing intervals. Racket, Python and
TypeScript support this campaign. Go, Nim and Julia still need wider bounds.

```sh
python -m unittest test_oracle.OracleProperties.test_big_integer_bounds_and_tape
python differential.py --replay reports/bigint-before.json
python differential.py --replay-all reports/bigint-before.json
python differential.py --replay-all reports/bigint.json
python differential.py --family bigint --cases 600 --vary-budget --out fresh.json
```

The reduced witness draws once from [2^128 − 255, 2^128] with seed
2150673648304792818. The expected offset below the upper bound is 85.
The original TypeScript implementation returned 84. For random bytes,
use bits 32–39 of each stream word. The direction bit for a magnitude
that fits both sides is bit 63. The case stream restarts for each example.

## Wide threshold shrink traces

The unsigned-threshold family draws thresholds in [1, upper] with upper
bounds from 1 to 65,535. In particular 255, 256 and 257 exercise the
transition to the extra byte probes. Keep the original failure categories
separate. A mismatch in the accepted flag can indicate that two engines
tried different values even when they eventually report the same minimum.

```sh
python -m unittest test_reference.Properties.test_threshold_shrinking
python differential.py --replay reports/unsigned-threshold-before.json --export /tmp/unsigned-threshold.json
cmp /tmp/unsigned-threshold.json ../fixtures/oracle/unsigned-threshold.json
python differential.py --replay-all reports/unsigned-threshold-before.json
python differential.py --replay-all reports/unsigned-threshold.json
python differential.py --family unsigned-threshold --cases 300 --vary-budget --out fresh.json
```

The two reduced inputs exercise the first prefix probe at a stalled
minimum of 256 and the first high-byte probe for a failure above 511.
The original report records 24 choice differences and 14 acceptance
differences. The witness export records all observed attempts, the final
choice and the raw failure blob for independent replay.

## List boundaries and continuation choices

The list-boundaries family varies minima from zero to 16, extra capacity
from zero to 32 and integer radii up to 2^53 + 1. Fixed-size arrays have
no continuation choices. Variable-size arrays have one boolean before
each element and a final false. The semantic test checks which of those
decisions were forced by the size bounds.

```sh
python -m unittest test_reference.Properties.test_list_choice_layout
python differential.py --replay-all reports/typescript-lists.json
python differential.py --family list --family list-boundaries --family sum --vary-budget --cases 150 --out fresh.json
```

## Identical results from different branches

The alias-branches family builds a sequence whose elements can come
from a constant, a singleton integer or a sample of repeated values.
Every branch returns the same value. The selector and any following
integer or sample index must remain visible in the choice tape, even
when mutation changes the selected path without changing the result.

```sh
python -m unittest test_reference.Properties.test_identical_results_have_distinct_choice_paths
python differential.py --replay-all reports/typescript-composition.json
python differential.py --family alias-branches --cases 100 --vary-budget --out fresh.json
```

## String and floating-point boundaries

The string-boundaries family combines fixed and variable lengths around
100 with alphabets on either side of the 256-character sampling cutoff.
The float-adjacent family draws one to four representable steps from a
power of two, varying sign, exponent and precision. The oracle tests check
the number of steps, membership and exact width independently.

From this directory run `python -m unittest test_oracle` and
`python differential.py --replay-all reports/float-adjacent.json`.
Run `python mixed_replay.py` to regenerate [two mixed failure tapes](reports/mixed-replay.json).
The pinned frontend shrinks an always-failing tuple of a binary32 value,
bytes and supplementary Unicode text, then replays each resulting blob.
The short example uses raw bytes and the longer one uses zlib. These are
replay checks only. They do not assert a particular shrink transcript.

## Wide integer rounding

The integer-tails family samples positive or negative intervals whose
magnitudes cross binary64's unit-spacing boundary. Of [160 original
inputs](reports/integer-tails-before.json), four exposed a difference in
Python and Nim. The reduced witness uses seed 11941615908667851908 and
31 cases in the interval from −2⁶¹ to −2⁵¹. On call 30 the expected
integer is −427015873581530304. The system expm1 produced −427015873581530240.
Using the same SunPro range reduction as Racket fixes both affected engines.
Run each command with the target worker appended after `--worker`.

```sh
python differential.py --replay reports/integer-tails-before.json
python differential.py --replay-all reports/integer-tails-before.json
python differential.py --family integer-tails --cases 160 --vary-budget --out fresh.json
```

## List prefixes and coarse probes

The [Ruby holdout](reports/ruby-holdout.json) exposed an ordering
difference after redistribution. For seed 18012348902572729743, budget 1,
element range 0 through 7, size 0 through 3 and sum threshold 6,
the reference tries [0] before [0, 0] after reaching [0, 0, 6].
At the size limit the stop flag is forced. Below the limit, sorting
booleans can swap that flag left before the prefix sweep. The latter
order is covered by run 454 in fixtures/extra.json (zero-based).

The 51st family, sum-triplets, varies the element ceiling from 2 to 32
and the threshold from half that ceiling (rounded up) to the ceiling.
This also crosses the coarse reduction cutoff in libhegel's
native/shrinker/coarse.rs. With a zero lower bound it probes unforced
integers through 10 as potential branch selectors. A value of 11 skips
this probe even if subsequent values in the same list qualify.

```sh
python differential.py --replay reports/ruby-holdout.json
python differential.py --family sum-triplets --vary-budget --cases 200 --seed 8534402957415442837 --out fresh.json
```

The [original Ruby run](reports/sum-triplets.json) found 93 disagreements
in 200 inputs. Correcting the coarse probe cutoff made all 200 generated
inputs match in the [repeat](reports/sum-triplets-fixed.json). Shrinking
those original disagreements by category produced two more cases to test.
One exposed a second bug despite the green repeat. With seed
18121792426341327168 and budget 1, [3, 4, 4] becomes [3, 3, 3]. The next
duplicate reduction must consider all three positions together before
trying individual positions. Engines now rebuild groups after each
productive pass. Always run both commands when a report contains findings.

```sh
python differential.py --replay reports/sum-triplets.json
python differential.py --replay-all reports/sum-triplets.json
```

## Check several workers against the same live oracle

Use recheck.py to include every generated input and reduced witness in
the selected families. Each command is one quoted argument. The harness
starts a process directly for each command, records one Rust run per
input, then compares every worker against that run. A difference produces
a JSON line naming the worker, input, origin and first differing field.
A failing worker or an empty selection also exits nonzero.

```sh
python recheck.py --family sum --family sum-triplets \
  reports/ruby-holdout.json reports/sum-triplets.json reports/sum-triplets-fresh.json \
  --worker 'racket ../implementations/racket/worker.rkt' \
  --worker 'python -S ../implementations/python/worker.py' \
  --worker 'ruby --disable-gems ../implementations/ruby/worker.rb'
```

## Deeper recursion and leaf budgets

The tree-budgets family pairs depth limits 6 through 9 with one to 32
leaves. Integer leaf values range from −2 to 2 or a narrower interval,
increasing the likelihood of repeated subtrees. The [64 cases](reports/tree-budgets.json)
and [100 shallower programs](reports/ruby-tree.json) matched all eight
worker paths. Compare against a new campaign with the following command.

```sh
python differential.py --family tree-budgets --vary-budget --cases 64 --out fresh.json
```

## Sparse integer thresholds

The sparse-threshold family uses a divisor from 10 through 32, symmetric
bounds at multiples of that divisor and a positive failure threshold.
It suppresses FilterTooMuch to reach the shrinker even with many rejections.
The earlier divisible family stopped at width 120. These examples can
cross 255, where the shrinker begins trying leading bits of the current
distance. In this pass Rust keeps the sign of the current value. Trying
the opposite sign as well adds spurious callbacks. For seed
8129528345297630327, budget 64, bounds ±260, divisor 26 and threshold
202 the reference tries 2, 8, 16, 32 and 65 at calls 64–68 (zero-based).

All nine worker paths including C# matched the [48-case repeat](reports/sparse-threshold.json).
The campaign seed is fixed here so the initial 24 cases are included.

```sh
python differential.py --family sparse-threshold --seed 12707539444896944814 --vary-budget --cases 48 --out fresh.json
```

## Unicode scalar boundaries

The unicode-seams family uses reversed, overlapping alphabets on both
sides of UTF-8 width changes, the surrogate range, the supplementary
plane boundary and the last scalar. It includes NUL and a combining
mark. All nine worker paths matched [96 fresh programs](reports/unicode-seams.json).
The oracle suite independently checks scalar counts, alphabet membership
and UTF-16 round trips.

## Probability neighbors and worker repeatability

The probability-neighbors family draws the nearest binary64 probabilities
on either side of zero, the smallest normal, 2⁻⁶⁴, one half and one,
clipping to the unit interval. The semantic test checks the exact recorded
probability and that only the endpoints are forced. All ten worker paths
matched the [80-case campaign](reports/probability-neighbors.json).

Run `python repeatability.py` for Racket or pass `--worker` followed by
another worker command. Each of 5,000 requests is compared against the
[same oracle trace](reports/repeatability.json) in a single process.
This deliberately bypasses the campaign cache. It tests whether the same
program, seed and budget still yield identical traces after runtime warm-up.
All ten workers passed. See [F21](../FINDINGS.md#f21-native-f-shifted-the-stream-after-warm-up).

## Unsigned dependent bounds

The dependent-unsigned family draws two integers around 2⁶³, 10¹⁹ or
2⁶⁴ − 1 and a third between them. Case budgets cross the first mutation
opportunity. The semantic test checks the third choice's bounds against
the first two draws and independently constructs decimal integer tags.
See [F22 and F23](../FINDINGS.md#f22-go-and-nim-rejected-unsigned-dependent-bounds).

Run from properties with the pinned oracle and built workers. The saved
campaigns contain 96 initial and 128 fresh inputs.

```sh
python recheck.py reports/dependent-unsigned.json reports/dependent-unsigned-holdout.json \
  --worker 'racket ../implementations/racket/worker.rkt' \
  --worker 'dotnet ../implementations/fsharp/Check/bin/Release/net8.0/Check.dll'
python differential.py --replay reports/go-dependent-unsigned-before.json --worker /tmp/go-worker
python differential.py --replay reports/nim-dependent-unsigned-before.json --worker ../implementations/nim/build/worker
python differential.py --replay reports/julia-dependent-unsigned-before.json --worker julia --project=../implementations/julia ../implementations/julia/worker.jl
```

## IPv4 network boundaries

The ipv4-boundaries family anchors networks at zero, the top of the
address space and both sides of the high bit. Prefixes cross octet
boundaries and include /31 and /32. The oracle tests every prefix length
from 0 to 32 and verifies that the one integer choice includes both the
network and broadcast addresses, even when they coincide. The choice
remains unforced for /32. See the [address campaign](reports/fsharp-addresses.json).

### Bounded float ranking

The float-subnormal family samples signed intervals of one to 32 multiples
of the width's smallest positive value. The float-fraction family places
dyadic bounds strictly between consecutive integers. Both vary width and
exclude zero. The first callback probes the simplest choice. Later callbacks
probe distribution fallbacks, raw choices and rounded values.

From properties, regenerate a campaign and replay the saved witnesses with

```sh
python differential.py --family float-subnormal --family float-fraction --cases 96 --vary-budget --out /tmp/rank.json --worker racket ../implementations/racket/worker.rkt
python recheck.py reports/float-rank-before.json reports/float-rank.json --worker 'racket ../implementations/racket/worker.rkt' --worker 'python -S ../implementations/python/worker.py'
```

See [F24 and F25](../FINDINGS.md#f24-native-engines-chose-the-wrong-first-bounded-float)
for the two distinct causes. The [original F# run](reports/float-rank-before.json)
contains 128 inputs and two reduced cases. The [Racket holdout](reports/float-rank.json)
adds 192 fresh inputs.

### Probability precision

The probability-mantissa family generates odd numerators over powers
of two with 2 to 53 fractional bits. This includes values between the
thousandths used in weighted and exercises serialization without decimal
rounding. The [C++ campaign](reports/cpp-booleans.json) checks 64 such
programs alongside four earlier families.

### Integer landmarks

The integer-landmarks family places a power of ten, a factorial or a
primorial inside an interval with width up to 4,096. It reflects the
interval across zero and targets the change of sampling strategy at
a difference of 256 between inclusive bounds. See the
[144 generated cases](reports/integer-landmarks.json).

### Divisibility inside failure windows

The divisible-window family rejects nonmultiples and fails only inside a
bounded interval. A window can contain no admissible values. The oracle
checks the verdict for every callback and that accepted shrink attempts fail.
See the [C++ shrinking campaign](reports/cpp-shrink.json).

### Positive lower bounds

The offset-threshold family puts both the integer range and failure
threshold above zero. Widths include 255, 256 and 257. The [original
campaign](reports/offset-threshold-before.json) reduced two discrepancy
categories independently. See [F26](../FINDINGS.md#f26-scalar-reduction-started-from-zero-outside-the-interval)
and [192 fresh inputs](reports/offset-threshold.json). Reproduce from properties with

```sh
python recheck.py reports/offset-threshold-before.json reports/offset-threshold.json --worker 'racket ../implementations/racket/worker.rkt' --worker ../implementations/cpp/build/check
```

### Negative windows

The negative-window family puts the entire interval below zero. The
window can include the upper endpoint or stop short of it. The
[original campaign](reports/negative-window-before.json) includes a
one-value failure window. The [holdout](reports/negative-window.json)
adds 192 inputs. Run both signs together to check the order of probes.

```sh
python recheck.py reports/{negative-window,offset-threshold}{,-before}.json --worker 'racket ../implementations/racket/worker.rkt' --worker ../implementations/cpp/build/check
```

### Negative failures across zero

The crossing-window family varies the nonnegative endpoint independently
of the negative failure interval, including zero and values just above
and below equal magnitudes. This tests sign swaps and neighbor selection
when the two sides have different lengths. See [F28 and F29](../FINDINGS.md#f28-mixed-sign-ranges-lost-the-sign-swap-attempt),
the [original C++ report](reports/crossing-window-before.json) and the
[Python holdout](reports/crossing-window.json). From properties run

```sh
python recheck.py reports/{crossing-window,negative-window,offset-threshold}{,-before}.json --worker 'racket ../implementations/racket/worker.rkt' --worker ../implementations/cpp/build/check
```

### Decreasing maps

The descending-map family uses a negative odd multiplier and an offset.
A draw above the failure threshold must come from a negative integer.
Some programs also reject odd mapped outputs. The oracle replays a
failure against the unmapped generator to check which value the tape
preserves. See the [Racket campaign](reports/descending-map.json) and
[C++ comparison](reports/cpp-mapped.json).

### Dependent draws across machine-word bounds

The dependent-span family moves both endpoints at most three steps from
the signed or unsigned 64-bit limits. It draws two integers, then a third
between them. The oracle checks all three values and the bounds on every
node. The [C++ run](reports/cpp-dependent.json) includes these cases
alongside dependent, dependent-edges and dependent-unsigned.

### Uniqueness under repeated collisions

The unique-pressure family draws lists or sets from one to six distinct
integers. Minimum sizes can require the entire domain. Maximum sizes can
exceed it. The oracle checks the returned order for sets, duplicate
exclusion and size limits, including interruptions before a value exists.
See [80 Racket inputs](reports/unique-pressure.json) and the
[collection campaign](reports/cpp-vectors.json).

### Failures that need at least two positive elements

The default families `sum-pairs` and `sum-wide-pairs` draw up to two
integers in [0, h]. The threshold ranges from h+1 to 2h. The first
family uses h in [1, 6] and the second uses [7, 127]. Short budgets
can pass without reaching a failing pair. We compare those traces too.

Run these commands from `properties/` with the pinned oracle. The default
worker is Racket. Repeat `--worker` on `recheck.py` for other builds.

```sh
python differential.py --family sum-pairs --cases 48 --seed 10827724538278907796 --out /tmp/pairs.json
python differential.py --family sum-pairs --cases 384 --vary-budget --seed 3247378229399819876 --out /tmp/more.json
python differential.py --family sum-wide-pairs --cases 256 --vary-budget --seed 14397752132449926904 --out /tmp/wide.json
python recheck.py reports/sum-pairs-before.json reports/sum-pairs.json reports/sum-wide-pairs.json reports/cpp-sums.json --worker 'racket ../implementations/racket/worker.rkt'
```

[The C++ discovery report](reports/sum-pairs-before.json) contains 46
disagreements in 48 cases at e6f9d26 and one reduced witness per category.
All eleven workers originally disagreed on the same 46 inputs. Each now
matches those 48, the three reductions, [384 more](reports/sum-pairs.json),
[256 wider cases](reports/sum-wide-pairs.json) and [192 older sum cases](reports/cpp-sums.json).
See [F30 through F33](../FINDINGS.md#f30-a-sum-that-requires-two-elements-changes-shrink-order)
for callback-level examples and compression boundaries.

The default `sum-required-triples` family raises the length cap to three
or four and requires a sum in [2h+1, 3h]. It exposed the differences below.

### Three required elements

The [discovery campaign](reports/sum-required-triples-before.json)
found 26 differences in 36 C++ inputs at 97fa169. Seven first diverged
on acceptance and 19 on choice nodes. Hegel reduced both categories.
[Two fixes](../FINDINGS.md#f32-larger-failing-lists-still-need-general-shrinking)
cover structural probes and group membership. The Python engine, its
frontend and C++ then matched the discovery cases, the two reductions
and [128 varied-budget cases](reports/sum-required-triples-python.json).
The combined historical rerun matched 1,636 generated and eight reduced
cases on each path. Other ports are tracked separately.

```sh
python differential.py --family sum-required-triples --cases 36 --seed 13978599854878678663 --out /tmp/discovery.json --worker ../implementations/cpp/build/check
python differential.py --family sum-required-triples --cases 128 --vary-budget --seed 3211123764221391656 --out /tmp/holdout.json --worker python -S ../implementations/python/worker.py
python recheck.py reports/sum-required-triples*.json reports/sum-pairs*.json reports/sum-wide-pairs.json reports/cpp-sums.json reports/sum-triplets*.json --worker ../implementations/cpp/build/check --worker 'python -S ../implementations/python/worker.py' --worker 'python -S ../implementations/python/frontend_worker.py'
```

Racket passed the same 1,644 checks, all frozen runs and 28 self-hosted
properties. Its new property varies the number of required positive
values, checks the sum on each failure and replays the final choices.
It also matched [96 additional generated cases](reports/sum-required-triples-racket.json).

```sh
python differential.py --family sum-required-triples --cases 96 --vary-budget --seed 9681122573468894274 --out /tmp/racket-triples.json
```

After Racket, Python and C++ matched the three reports above, each
remaining worker disagreed on 115 of those 262 inputs. The repairs
covered five-choice cuts, partial prefixes, integer transfers over
multiple positions and duplicate group ordering. All eleven workers
then matched these inputs and the [160-case holdout](reports/sum-required-triples-fresh.json).
The 71st default family retains its original salt.

```sh
python differential.py --family sum-required-triples --cases 160 --vary-budget --seed 4139187488042134167 --out /tmp/fresh-triples.json --worker python -S ../implementations/python/worker.py
python recheck.py reports/sum-required-triples*.json --worker 'racket ../implementations/racket/worker.rkt'
```

### Binary length boundaries

The 72nd default family `byte-lengths` varies lengths around 0, 1,
100, 128, 256 and 512 with both fixed and variable widths up to 257.
The oracle checks inclusive bounds and strict base64 decoding. All
eleven workers matched [256 new cases](reports/cpp-bytes.json) across
this family and the original binary family. To regenerate from properties

```sh
python differential.py --family binary --family byte-lengths --cases 128 --vary-budget --seed 320480152645637292 --out /tmp/bytes.json --worker ../implementations/cpp/build/check
```

### Character filters

The default `character-filters` family calls the public character
generator with an inclusive code point interval, a codec, inclusions and
exclusions. The oracle observes a single string choice of size one.
This exercises bounds at the surrogate gap, the first ASCII digits, the
Latin-1 limit and the final Unicode scalar. The default `text` and
`alphabet` families still cover whole strings.

```sh
worker=../implementations/cpp/build/check
python differential.py --family character-filters --cases 256 --vary-budget --seed 13571121418134852502 --out /tmp/characters.json --worker "$worker"
python recheck.py --family unicode --family alphabet --family text --family unicode-seams --family string-boundaries --family binary --family byte-lengths reports/*strings.json reports/cpp-text.json reports/cpp-bytes.json --worker "$worker"
```

At f6c77cb the native Python frontend, standalone Python worker and
Racket worker rejected all 256 character programs. The repaired workers
matched those, [280 string and binary inputs](reports/cpp-text.json)
and [128 fresh filter programs](reports/racket-characters.json).
Hegel generated the inputs for both campaigns. The second campaign
ran against Racket first. See [F35](../FINDINGS.md#f35-a-character-filter-can-select-just-nul).

```sh
python differential.py --family character-filters --vary-budget --cases 128 --seed 8191588788382323589 --out /tmp/racket-characters.json
python recheck.py reports/cpp-characters.json reports/racket-characters.json --worker ../implementations/cpp/build/check --worker 'racket ../implementations/racket/worker.rkt' --worker 'python -S ../implementations/python/worker.py' --worker 'python -S ../implementations/python/frontend_worker.py'
```

The [third campaign](reports/character-filters-fresh.json) adds 128
programs with a fresh seed. All eleven worker paths matched the oracle on
512 filter inputs across the three campaigns and 280 earlier text and
binary programs. This includes both Python paths and one shared Ruby
worker. To repeat for any built worker, set `worker` as above and run

```sh
python differential.py --family character-filters --vary-budget --cases 128 --seed 7073494116633850479 --out /tmp/fresh.json --worker "$worker"
python recheck.py reports/cpp-characters.json reports/racket-characters.json reports/character-filters-fresh.json reports/cpp-text.json --worker "$worker"
```

The family joined the default suite at the same salt index to preserve
older seeds. Filters cover valid combinations of ASCII, Latin-1 and
UTF-8 with explicit ranges and character sets. They do not exercise
Unicode categories or invalid argument reporting.

### Largest finite floats

`float-extremes` chooses a width, sign and distance of 1 through 64 ULPs
from the largest finite magnitude. It either closes the interval at
that extreme or leaves the outer side unbounded to admit infinity.
The [192 new programs](reports/float-extremes.json) and
[384 controls](reports/cpp-floats.json) matched on all eleven worker
paths. C++ also passed 3,694 generated inputs and two reduced witnesses
from the float reports including the 384 controls, before the new family.

```sh
worker=../implementations/cpp/build/check
python differential.py --family float-extremes --cases 192 --vary-budget --seed 13847232672221130937 --out /tmp/extremes.json --worker "$worker"
python differential.py --family float32 --family float64 --family float-bounds --family float-adjacent --family float-fraction --family float-subnormal --cases 64 --vary-budget --seed 7343503305620878803 --out /tmp/controls.json --worker "$worker"
python recheck.py reports/float-extremes.json reports/cpp-floats.json --worker "$worker"
```

### Signed zero bounds

`float-zero` generates singleton negative zero, both zero signs together,
one-sided negative-zero upper bounds and windows reaching up to 32
subnormal steps from zero. The initial C++ run had 11 differences in 16
programs. After the bound correction, Python exposed a second issue in
7 of 192 programs. Each report includes a Hegel-reduced witness. Racket
matched the fresh 192-program holdout. See [F37](../FINDINGS.md#f37-negative-zero-as-an-upper-bound)
and [F38](../FINDINGS.md#f38-the-successor-of-negative-zero-depends-on-the-sampling-path).
The reports preserve the original mismatches and the input sign in JSON.

```sh
worker=../implementations/cpp/build/check
python differential.py --family float-zero --vary-budget --cases 16 --seed 17928827591220961482 --out /tmp/zero-first.json --worker "$worker"
python differential.py --family float-zero --vary-budget --cases 192 --seed 5297027049496931528 --out /tmp/zero-next.json --worker python -S ../implementations/python/worker.py
python differential.py --family float-zero --vary-budget --cases 192 --seed 9092311271685158038 --out /tmp/zero-fresh.json --worker racket ../implementations/racket/worker.rkt
python recheck.py reports/float-zero*.json reports/cpp-floats.json reports/float-extremes.json --worker "$worker"
```

After both repairs, all eleven paths matched the 976 generated programs
and both reduced witnesses in the final command, repeated with each
worker. The default campaign now includes `float-zero`.

### Repeated populations

`repeated-populations` cycles through one to three values in populations
of zero to 17 positions. It requests permutations and subsequences with
varying bounds. Semantic checks compare multiplicities and consume a
single forward iterator to verify subsequence order. The oracle also
checks the sequence of shrinking index bounds when every value is equal.

All eleven workers matched the [128 programs](reports/repeated-populations.json)
and [24 dictionary programs plus one reduced witness](reports/cpp-dict-before.json).
The original C++ attempt disagreed on 19 dictionary programs. The
[336 fresh C++ cases](reports/cpp-finite.json) cover the seven earlier
families below.

```sh
worker=../implementations/cpp/build/check
python differential.py --family repeated-populations --cases 128 --vary-budget --seed 6079471637068625155 --out /tmp/population.json --worker "$worker"
python differential.py --family permutation --family subsequence --family dict --family flatmap --family palette --family filter --family discard --cases 48 --vary-budget --seed 7911174773692154649 --out /tmp/finite.json --worker "$worker"
python recheck.py reports/repeated-populations.json reports/cpp-dict-before.json reports/cpp-finite.json --worker "$worker"
```

### Mixed records

The `mixed-records` family repeats a pair of branches inside a bounded
sequence. Each branch can return zero with no further draws, a bounded
integer, or an integer and a Boolean. Copying a branch during mutation
can therefore change the length of the choice tape. The semantic check
validates the outer length, pair arity, exact types and integer bounds.

```sh
worker=../implementations/cpp/build/check
python differential.py --family mixed-records --cases 96 --vary-budget --seed 9572983769571193887 --out /tmp/mixed.json --worker "$worker"
python recheck.py reports/cpp-composition.json reports/cpp-mixed-records.json --worker "$worker"
```

### Recursive limits

`tree-limits` combines shallow trees with unreachable leaf targets
and deeper trees with one to eight permitted leaves. The integer
intervals exclude zero and sometimes contain just one value. The
semantic property walks the result and checks each leaf, arity, depth
and total leaf count. The [192-program campaign](reports/cpp-recursive.json)
also exercises the two earlier tree families. All eleven workers matched.

```sh
worker=../implementations/cpp/build/check
python differential.py --family tree --family tree-budgets --family tree-limits --vary-budget --cases 64 --seed 14793730479754384194 --out /tmp/trees.json --worker "$worker"
python differential.py --cases 12 --vary-budget --seed 16325451709597702009 --out /tmp/all.json --worker "$worker"
python recheck.py reports/cpp-recursive.json reports/cpp-78.json --worker "$worker"
```

The second command reproduced the [78-family campaign](reports/cpp-78.json)
at the revision adding `tree-limits`. Use the saved report to keep this
set of 936 programs fixed as new families join the default run.

### Half-probability thresholds

`probability-half` tests both sides of the signed 64-bit boundary in
the unsigned random word comparison. The representable spacing just
below 0.5 is half the spacing above it. The property checks threshold
spacing, unforced observations and monotonicity under a shared seed.
The Java worker and the eleven earlier paths matched all [384 generated
programs](reports/java-booleans.json) with varied budgets.

```sh
worker=../implementations/java/worker.sh
python differential.py --family boolean --family weighted --family probability-edges --family probability-neighbors --family probability-mantissa --family probability-half --cases 64 --vary-budget --seed 2213038044727489250 --out /tmp/java-booleans.json --worker "$worker"
python recheck.py reports/java-booleans.json reports/cpp-booleans.json --worker "$worker"
```

### Integer encoding boundary

Family 80, `integer-upper-seam`, straddles positive 2^63. The opt-in
`integer-seam` also tests the negative boundary ([F42](../FINDINGS.md#f42-four-native-workers-reject-bounds-below-signed-64-bit-minimum)).
Both use
widths from 1 through 4096 including 255, 256 and 257. The semantic
test checks both endpoints and a draw. Absolute values from 2^63
onward need the decimal integer tag, including the signed minimum.
The [original campaign](reports/java-integers-before.json) found
[F41](../FINDINGS.md#f41-java-logarithm-rounding-changes-wide-integers)
in two other families. Reproduce the follow-up from this directory.

```sh
worker=../implementations/java/worker.sh
python differential.py --family integer-upper-seam --cases 128 --vary-budget --seed 11307905893024298196 --out /tmp/upper.json --worker "$worker"
python differential.py --family integer --family wide --family integer-edges --family unsigned64 --family integer-tails --family integer-landmarks --family integer-seam --vary-budget --cases 96 --seed 6556853767673575207 --out /tmp/integers.json --worker "$worker"
python differential.py --family bigint --vary-budget --cases 128 --seed 13333363667713955751 --out /tmp/bigint.json --worker "$worker"
```

### List precision

Family 81 generates lists with at least two elements near positive and
negative powers of two. Adjacent integers can round to the same binary64
value. Mutation and deduplication must preserve their exact identities.
The semantic test checks element choices against callback values and
checks each continuation flag, including forced stops and the absence
of flags for fixed lengths.

```sh
worker=../implementations/java/worker.sh
python differential.py --family list --family list-boundaries --cases 96 --vary-budget --seed 12828875855796530391 --out /tmp/lists.json --worker "$worker"
python differential.py --family list-precision --cases 96 --vary-budget --seed 30063871892398034 --out /tmp/precision.json --worker "$worker"
python recheck.py reports/java-lists.json reports/java-list-precision.json --worker "$worker"
```

### Mapped windows

Family 82 composes a positive or negative affine map, a divisibility
assumption and an inclusive failure window. A generated pivot has an
output divisible by the divisor even when the scale shares factors with
it. The test checks every mapped value against the primitive choice,
the rejection and failure predicates, accepted shrink attempts and
replay of the final blob. The oracle can fail even on the initial zero.

From `properties/` with the compiled Java worker, reproduce the two campaigns.

```sh
worker=../implementations/java/worker.sh
python differential.py --family threshold --family even --family mapped --family mapped-even --family descending-map --family sparse --family exhausted --family window --family divisible --family unsigned-threshold --family sparse-threshold --family divisible-window --family offset-threshold --family negative-window --family crossing-window --vary-budget --cases 32 --seed 14993668423662498869 --out /tmp/java-scalar.json --worker "$worker"
python differential.py --family mapped-window --vary-budget --cases 160 --seed 2253364144097176190 --out /tmp/mapped.json --worker "$worker"
python recheck.py reports/java-scalar.json reports/java-mapped-window.json --worker "$worker"
```

### List sum byte boundaries

Family 83, `sum-byte-boundaries`, requires two positive integers to reach
a failure threshold. Bounds near 127 and 128 stress signed little-endian
integer encoding. Bounds near 255 and 256 also exercise the switch in
sampling algorithms. The semantic checks verify that interrupted attempts
have no completed draw, every failing list needs both elements and the
final blob reproduces the reported values.

Run from `properties/` with the Java test classes built.

```sh
worker=../implementations/java/worker.sh
python differential.py --family sum --family sum-triplets --family sum-pairs --family sum-wide-pairs --family sum-required-triples --vary-budget --cases 48 --seed 4125690391702019371 --out /tmp/sums.json --worker "$worker"
python differential.py --family sum-byte-boundaries --cases 96 --vary-budget --seed 2159487828286126665 --out /tmp/sum-bytes.json --worker "$worker"
python recheck.py reports/java-sums-fixed.json reports/java-sum-bytes.json --worker "$worker"
```

### Filter boundaries

Family 84, `filter-boundaries`, starts a narrow range on a rejected
multiple or reflects it across zero. The largest anchor is 2^62.
A draw can try up to three values. Each discarded attempt remains in
the choice nodes. Only the accepted value appears in the completed
draws. An exhausted draw interrupts the callback. Singleton ranges test
the filter health check and exhaustion with suppression enabled.

```sh
worker=../implementations/java/worker.sh
python differential.py --family filter --family flatmap --family discard --cases 48 --vary-budget --seed 9398977261733853897 --out /tmp/filter.json --worker "$worker"
python differential.py --family filter-boundaries --cases 64 --vary-budget --seed 16993515203770330759 --out /tmp/boundaries.json --worker "$worker"
python recheck.py reports/java-filter*.json --worker "$worker"
```

### Nested limits

Family 85 uses a list of pairs of lists. Each inner list draws from the
same Boolean or string alternatives. The two lists have the same
structural label but different length constraints. Each copied span must
still respect its destination bounds. The property checks every row and
element over 16 callbacks, including the mutation phase.

```sh
worker=../implementations/java/worker.sh
python differential.py --family flags --family palette --family product --family branch --family records --family nested --family alias-branches --family mixed-records --cases 40 --vary-budget --seed 5667409711832298522 --out /tmp/java-composite.json --worker "$worker"
python differential.py --family nested-limits --cases 96 --vary-budget --seed 4871277360068228109 --out /tmp/java-nested-limits.json --worker "$worker"
python recheck.py reports/java-composite.json reports/java-nested-limits.json --worker "$worker"
```

### Dictionary capacity

Family 86 draws dictionaries containing all or all but one key, with
populations of up to 16 keys. The semantic test walks the observed
choices in order. It checks that each key index refers to the remaining
population, every value corresponds to the selected key and no extra
termination flag is consumed once all keys are used. See [F47](../FINDINGS.md#f47-java-maps-retry-keys-that-the-portable-oracle-removes)
for the difference from Java's public map generator.

```sh
worker=../implementations/java/worker.sh
python differential.py --family unique --family set --family unique-pressure --family permutation --family subsequence --family repeated-populations --family dict --cases 48 --vary-budget --seed 15540180250997874011 --out /tmp/collections.json --worker "$worker"
python differential.py --family dict-capacity --cases 96 --vary-budget --seed 628631107866512372 --out /tmp/capacity.json --worker "$worker"
python recheck.py reports/java-collections.json reports/java-dict-capacity.json reports/java-sets-before.json --worker "$worker"
```

### Recursive tree capacity

The [tree campaign](reports/java-trees.json) covers 144 generated programs.
[Tree capacity](reports/java-tree-capacity.json) adds 96 cases at depths
1–6 with leaf limits immediately below, at and above the maximum number
of leaves in a full binary tree. Leaf intervals begin at −129, −3, 0 or
127 and include singleton ranges. The semantic check walks each returned
tree in preorder and compares branch decisions, depth-forced leaves and
integer values with the accepted suffix of the choice tape. A discarded
attempt can precede that suffix.

From this directory with the Java worker built, run

```sh
worker=../implementations/java/worker.sh
python differential.py --family tree --family tree-budgets --family tree-limits --cases 48 --vary-budget --seed 13407265413953877310 --out /tmp/trees.json --worker "$worker"
python differential.py --family tree-capacity --cases 96 --vary-budget --seed 311077733143954374 --out /tmp/capacity.json --worker "$worker"
```

All 240 programs matched across Racket, both Python workers, Ruby,
Nim, Go, Julia, TypeScript, C#, F#, C++ and Java. This comparison uses
the Python frontend's retry policy. The original frontends disagree
on that policy for some completed trees (see F48 in the findings).

### Mixed address choices

[The Java address campaign](reports/java-addresses.json) has 256 new
varied-budget cases. Racket, both Python workers, Ruby, Nim, Go, Julia,
TypeScript, C#, F#, C++ and Java matched all traces. The mixed-address
semantic property checks the family selector against the returned address,
reconstructs unrestricted addresses from octets or unsigned words, and
checks special network offsets against their host mask. It runs on fresh
Hegel-generated seeds without consulting a port's network tables.

```sh
python -m unittest test_oracle.OracleProperties.test_mixed_ip_choice_structure
python differential.py --family ipv4 --family ipv6 --family uuid --family ipv4-boundaries --cases 64 --vary-budget --seed 6697632519450442141 --out /tmp/java-addresses.json --worker ../implementations/java/worker.sh
```

### Binary length distribution

The `byte-plateau` family places the difference between maximum and
minimum length one below, at or one above twice the larger of five and
the minimum. Beyond that point the length probability stays constant.
The semantic check verifies one unforced byte choice, exact bounds,
payload equality with the callback and canonical base64 round trips.

[The campaign](reports/java-binary.json) matched all 192 programs on
Racket, both Python workers, Ruby, Nim, Go, Julia, TypeScript, C#, F#,
C++ and Java. Reproduce from this directory with

```sh
python -m unittest test_oracle.OracleProperties.test_byte_plateau_trace
python differential.py --family binary --family byte-lengths --family byte-plateau --cases 64 --vary-budget --seed 10229494520406760855 --out /tmp/java-binary.json --worker ../implementations/java/worker.sh
```

### Alphabet order

The `alphabet-order` family generates sparse alphabets around U+0030
and U+005A, reverses them and repeats each scalar. The semantic property
checks that sorting and deduplicating an alphabet preserves every event.
It also expands the stored intervals and verifies the exact scalar set.

[The campaign](reports/java-text.json) matched all 336 fresh inputs on
Racket, both Python workers, Ruby, Nim, Go, Julia, TypeScript, C#, F#,
C++ and Java. Run from this directory with

```sh
python -m unittest test_oracle.OracleProperties.test_alphabet_normalization
python differential.py --family text --family alphabet --family unicode --family unicode-seams --family character-filters --family string-boundaries --family alphabet-order --cases 48 --vary-budget --seed 1126146476224894849 --out /tmp/java-text.json --worker ../implementations/java/worker.sh
```

### Normal and subnormal boundary

The `float-normal-seam` family selects a sign and width, then places
endpoints within 32 smallest subnormal steps of the smallest normal
magnitude. The semantic property checks the minimum nonzero magnitude,
bounds, sign and width rounding against the unrounded choice.

[Eight float families](reports/java-floats.json) and [the boundary campaign](reports/java-normal-seam.json)
matched on all 512 inputs across Racket, both Python workers, Ruby, Nim,
Go, Julia, TypeScript, C#, F#, C++ and Java. Reproduce with

```sh
worker=../implementations/java/worker.sh
python differential.py --family float32 --family float64 --family float-bounds --family float-adjacent --family float-subnormal --family float-fraction --family float-extremes --family float-zero --cases 48 --vary-budget --seed 3590825652533782902 --out /tmp/java-floats.json --worker "$worker"
python differential.py --family float-normal-seam --cases 128 --vary-budget --seed 7865233689544899686 --out /tmp/java-normal-seam.json --worker "$worker"
```
