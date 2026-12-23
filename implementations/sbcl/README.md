# Property testing in Common Lisp

## Inspect the smallest even failure

Use a local function to draw an integer, reject odd values and fail at seven
or above.

[Verification](#verification)

```lisp
(load "hegel.lisp")
(in-package #:aufheben)

(let ((numbers (integers -30 30)))
  (flet ((property ()
           (let ((n (draw numbers)))
             (assume (evenp n))
             (when (>= n 7) (fail)))))
    (let ((result (check #'property :seed 7 :test-cases 128)))
      (when (typep result 'failure)
        (print (failure-values result)) ; (8)
        (replay #'property (failure-blob result))))))
```

### What to expect

The first failing even value is 8. The example prints its value list and
replays the saved choices.

---

Tested with SBCL 2.5.2 on Debian 13 x86-64 and system libz.so.1.
No Quicklisp packages or Hegel native libraries are required.
Load the public API from this directory.

Generators are nullary functions. Use `booleans` with an optional
probability or `map-generator` with a unary function and a generator.
`check` returns a failure object, `:pass`, `:health-check` or
`:unsatisfiable`. The `:observe` function receives a property list per
callback. Nested checks bind their own trial state. A replay signals an
error if the changed property no longer fails.

Combine generators with `vectors` (inclusive length bounds), `tuples`
(one value per generator) and `one-of` (one selected generator).
All three return nullary functions. Reuse a generator to let the engine
copy its complete choice spans between occurrences. The portable worker
groups equivalent generator shapes by passing a shared `:label`.

```lisp
(let ((pairs (vectors (tuples (list (booleans) (integers 0 9))) 1 4)))
  (check (lambda () (assert (<= 1 (length (draw pairs)) 4))) :seed 41))
```

## Verification

```sh
./test.sh
echo '{"seed":7,"budget":1,"program":{"kind":"integer","lo":0,"hi":9}}' | ./worker.sh
```

The native tests exercise 100 generated intervals with nested deterministic
checks, big integer tapes, mutation, reduction, failure replay, a changed
predicate, malformed input and rejection cutoffs. The standalone verifier
matched 707 complete runs, 24,237 callbacks and 198 replays. It skipped
32 unsupported runs. New tests cover 128 generated vectors of alternatives,
a reduced pair-copy regression and strict continuation replay.

From the properties directory, use the pinned oracle environment to repeat
the fresh campaign and historical checks.

```sh
w=../implementations/sbcl/worker.sh
python differential.py --family integer --family dependent --family weighted \
  --family mapped --family dependent-pool --family bigint --family product \
  --family signed-endpoints --cases 48 --vary-budget --seed 84256101 \
  --out /tmp/sbcl-fresh.json --worker "$w"
python recheck.py /tmp/sbcl-fresh.json reports/elixir-scalars.json \
  --replay --check-fixed --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
python matrix.py --out /tmp/sbcl-matrix.json --worker sbcl "$w"
```

384 fresh and 1,344 historical programs matched, with 302 independent
replays and 302 changed-predicate controls. The mixed tape campaign passed
21 raw and 43 compressed cases including prefix and decoder checks.

## Collection campaigns

From the properties directory with the pinned oracle, SBCL and Racket
on PATH, use Bash to reproduce the comparisons.

```bash
w=../implementations/sbcl/worker.sh
python differential.py --family list --family list-boundaries --family list-precision --family list-saturation \
  --family fixed-vector-copies --family flags --family palette \
  --cases 128 --vary-budget --seed 415670177 --out /tmp/sb170fresh.json --worker "$w"
python differential.py --family records --family nested --family branch --family alias-branches \
  --family nested-alias-paths --family mixed-records --family nested-limits \
  --cases 128 --vary-budget --seed 415670180 --out /tmp/sb170new.json --worker "$w"
python recheck.py /tmp/sb170{fresh,new}.json \
  reports/{erlang-list-before,java-list-precision,java-lists,zig-product-before,dependent-compact-before,sbcl-records-before,sbcl-prefix-before}.json \
  --worker "$w" --worker "racket ../implementations/racket/worker.rkt"
python differential.py --family list-saturation --family product \
  --cases 24 --vary-budget --seed 415670181 --control --out /tmp/sb170ctrl.json --worker "$w"
python recheck.py /tmp/sb170ctrl.json --worker "$w"
```

The two fresh campaigns matched 896 programs each. The control deliberately
corrupts a required continuation flag or a mutation-era tuple flag when
available. It produced 24 list and eight tuple differences. All 48 original
inputs and two reductions matched with the control disabled.

## Retry and position checks

Use `(vectors element minimum maximum :unique t)` to retain the first
occurrence of each distinct value under Common Lisp's `equal` predicate.
The worker sorts the result for portable integer sets after recording the
attempts. `filtered` tries an element up to three times. Exhaustion before
a complete draw interrupts the case. No value reaches the property from
that draw.

```lisp
(let ((g (vectors (integers 0 3) 2 5 :unique t)))
  (check (lambda ()
           (let ((xs (draw g)))
             (assert (= (length xs) (length (remove-duplicates xs))))))
         :seed 17 :test-cases 80))
```

`selections` removes population positions as they are chosen. Equal
values at different positions remain eligible. Use `:ordered t` for
subsequences or supply a generator with `:values` to build a hash table
with distinct keys. `bind-generator` constructs a second generator from
the first value. The worker uses it to draw a length and that many flags.

Run from `properties/` in Bash with SBCL 2.5.2 on PATH, the pinned oracle
installed and the other workers built.

```bash
b=../implementations
w=$b/sbcl/worker.sh
hs=$(cd "$b/haskell" && cabal list-bin exe:check)
python differential.py --family unique --family set --family unique-pressure --family unique-precision --cases 128 --vary-budget --seed 1451811 --out /tmp/s181a.json --worker "$w"
python differential.py --family permutation --family subsequence --family repeated-populations --family flatmap --family dict --family dict-capacity --family filter --family filter-boundaries --family discard --cases 96 --vary-budget --seed 1451812 --out /tmp/s181b.json --worker "$w"
python recheck.py /tmp/s181a.json reports/unique-pressure.json --worker "$hs" --worker "$w" --worker "$b/zig/zig-out/bin/worker" --worker "racket $b/racket/worker.rkt"
python recheck.py /tmp/s181b.json reports/{clojure-flatmap-before,cpp-dict-before,java-dict-capacity,repeated-populations,zig-filter-before}.json --worker "$w" --worker "$b/zig/zig-out/bin/worker" --worker "racket $b/racket/worker.rkt"
# Deliberately drop a repeated attempt. Expect a nonzero exit.
python differential.py --family unique-precision --family filter --control --cases 16 --budget 12 --seed 1451813 --out /tmp/s181c.json --worker "$w"
python recheck.py --family filter --family filter-boundaries --family discard --family unique-precision /tmp/s181b.json /tmp/s181c.json reports/zig-filter-before.json --worker "$w" --worker "racket $b/racket/worker.rkt" --worker "python -S $b/python/worker.py"
```

Haskell, SBCL, Zig and Racket matched 512 fresh and 80 historical
uniqueness programs. SBCL, Zig and Racket matched another 864 fresh
programs, 452 historical programs and five reductions. The comparator
caught all 16 hidden duplicates and 16 missing filter retries.

## Fixed integer pairs

Use a fixed vector of two integers with lower bound zero. The property
below shrinks to `#(3 9)`. The observer records incomplete deletions as
interrupted callbacks without draws. Independent replay still rejects
a tape that ends before the second integer.

```lisp
(let ((g (vectors (integers 0 9) 2 2)))
  (flet ((property () (when (>= (reduce #'+ (draw g)) 12) (fail))))
    (let ((result (check #'property :seed 7 :test-cases 128)))
      (assert (equalp '(#(3 9)) (failure-values result)))
      (replay #'property (failure-blob result)))))
```

Run from `properties/` in Bash with the pinned oracle.

```bash
w=../implementations/sbcl/worker.sh
python differential.py --family fixed-pair-sum --family fixed-pair-bytes --family fixed-pair-wide --cases 32 --vary-budget --seed 1451879 --out /tmp/sb187f.json --worker "$w"
python recheck.py /tmp/sb187f.json --worker "$w" --check-fixed --replay-only
python recheck.py reports/{pair-cache,pair-limit,zig-pair-limit-before,fixed-pair-before,erlang-pair-before,fixed-pair-fresh,fixed-pair-bytes,fixed-pair-wide}.json --replay --check-fixed --worker "$w"
```

All 96 fresh cases matched. The 35 failing inputs passed independent
replay and returned the expected passing callback and consumed tape
after raising the threshold. The historical check matched 1,016 generated
cases, five reductions and 19 witnesses, including 601 independent replays
and 601 changed thresholds. The native tests also check the limit of
500 improvements, reached after 1,092 probes in one wide pair example.

## Binary trees

`(binary-trees leaf depth maximum)` draws either a value from the leaf
generator or a two-element vector of subtrees. Depth zero forces a leaf.
The maximum counts leaves in the returned tree. A draw can consume more
leaf choices while retrying. A zero leaf budget exhausts all nine attempts
and interrupts the draw.

```lisp
(let ((tree (binary-trees (integers -2 2) 3 5)))
  (check (lambda () (draw tree)) :seed 1 :test-cases 18))
```

The [native tests](tests.lisp) check 128 generated depth and leaf limits.
They replay all 18 draws from this example under a failing property and
reject a missing ordinary retry marker, a missing leaf or an invalid
target. At the depth limit and after two completed retries, the engine
records a forced false decision even if the tape slot is stale or
absent. Failure shrinking for recursive structures is still open.

From `properties/` with the pinned oracle, run the four tree families
and compare the fresh inputs alongside the saved campaigns.

```bash
w=../implementations/sbcl/worker.sh
python differential.py --family tree --family tree-budgets --family tree-limits --family tree-capacity \
  --seed 844194 --cases 48 --vary-budget --out /tmp/sb194fresh.json --worker "$w"
python recheck.py reports/{trees,tree-budgets,java-tree-capacity,java-trees}.json \
  /tmp/sb194fresh.json --worker "$w"
```

All 604 saved programs and 192 varied-budget programs matched the complete
callback histories, choices and results with hegeltest 0.6.1 and
libhegel 0.53.8.

## Limits

The worker handles scalar integers, binary32 and binary64 floats, dependent integer intervals, booleans,
weighted booleans, affine transformations, constants, sampling, tuples, branches, filters,
unique integer collections, positional samples, Boolean dictionaries,
dependent Boolean lists, bounded vectors, byte strings, Unicode text, character filters and recursive binary trees. Failure reduction covers single integer choices, fixed integer pairs and variable integer vectors with sum predicates. General
collection shrinking, multiple failures, arbitrary exceptions, float shrinking, state machines, database and target search remain
open. The encoder follows short single-block compression through 8,192 raw
bytes. Longer payloads fall back to system
zlib and may differ in compressed bytes. The binary logarithm primitive
and system library loading are SBCL-specific.

### Repeated choices in required lists

The [larger minimum campaign](../../properties/README.md#required-list-elements-and-repeated-choices)
checks 88 generated programs and two reductions with three to five
required integers. All 90 traces, independent failure replays and
changed thresholds matched. The smallest examples include three
identical interruptions before the engine finishes shrinking.

### Shrink order after a deletion

At seed 1451900 and budget 3, draw three to five integers between 0
and 3 and fail if their sum reaches 9. The [native regression](tests.lisp)
checks 198 callbacks. After accepting a deletion on callback 131,
the engine tries `[3, 0, 3]`. It reaches `[1, 1, 1]` five probes later.
The [saved programs](../../properties/README.md#checking-list-callbacks-across-workers)
also cover fixed pairs and cases where optional elements are necessary.

### Child streams

Use `clone-stream` inside a property. An optional parent argument creates
a grandchild. Pass the child as the second argument to `draw` for integer
or Boolean choices. Each child expires when the callback returns.

```lisp
(flet ((property ()
         (let ((child (clone-stream (clone-stream))))
           (when (>= (draw (integers 0 32) child) 7) (fail)))))
  (let ((result (check #'property :seed 7 :test-cases 100)))
    (assert (equal '(7) (failure-values result)))
    (replay #'property (failure-blob result))))
```

A nested integer shrinks through its enclosing streams. A pair can use
the same domain or different zero-based upper bounds. Two sibling
streams can each draw one integer from a distinct domain when both
are created before the first draw. Use
`:shrink nil` with `check` to reproduce a mixed failure without
minimizing it. Replay validates nested records through depth 100 and
keeps only the consumed prefix of each stream.

From `properties/` under SBCL 2.5.2, hegeltest 0.6.1 and libhegel 0.53.8,
the following run matched all 216 varied-budget histories. The prefix
check passed 42 probes. Exact replay matched 807 failures and 807
changed predicates, skipping 239 nonfailures.

```bash
worker=../implementations/sbcl/worker.sh
families=()
for f in clone-{streams,failures,cancellation,interleaved,idle-chain,shrink,window,offset-window,unsigned-seam}; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --vary-budget --seed 1452595 --cases 24 --out /tmp/sbcl-streams.json --worker "$worker"
python clone_prefix.py --out /tmp/sbcl-prefix.json --worker sbcl "$worker"
python recheck.py reports/{v-streams,java-streams,java-streams-before,branch-blocks-before,branch-blocks,branch-probe}.json --replay-only --check-fixed --exact-blob --worker "$worker"
```

The 17 paired families matched all 204 fresh histories using seed
1452596. A regression at seed 0 and budget 1 draws from 0 through 0,
then 0 through 1 on the same child and fails unconditionally. The
second choice still admits a positive probe at callback 19. Skipping
that probe leaves the same minimum but changes the trace.

```bash
pairs=()
for f in $(python -c 'import json; print(*(x["family"] for x in json.load(open("reports/erlang-pairs.json"))["batches"]))'); do
  pairs+=(--family "$f")
done
python differential.py "${pairs[@]}" --vary-budget --seed 1452596 --cases 12 --out /tmp/sbcl-pairs.json --worker ../implementations/sbcl/worker.sh
```

From `properties/`, the [boundary checks](../../properties/scalar_replay.py) matched all
58 probes. Another 630 matched with `--cases 12` at the default seed.

```sh
python scalar_replay.py --signed-boundary --worker ../implementations/sbcl/worker.sh
python scalar_replay.py --cases 12 --worker ../implementations/sbcl/worker.sh
```

### Counted integer draws

`draw-counted` returns two values, a count and a vector of that length.
It records the count and each element as separate integer draws. With
`:sized t`, the upper element bound is the maximum divided by the count,
rounded down. At count zero the callback receives an empty vector.

```lisp
(in-package #:aufheben)
(flet ((property ()
         (multiple-value-bind (n xs) (draw-counted 6 :sized t)
           (assert (= (length xs) n))
           (when (>= n 3) (fail)))))
  (let ((result (check #'property :seed 55 :test-cases 32)))
    (assert (equal (failure-values result) '(3 0 0 0)))
    (replay #'property (failure-blob result))))
```

The counted reducer supports one counted sequence per callback with
a verdict determined by the count. Positive minima require a maximum
of ten or less. Cases that fail at zero also exercise larger bounds
through 65. The [native tests](tests.lisp) cover 227 callbacks at seed
55, a ten-element minimum and a partial callback with sixteen fresh
elements before interruption. These limits leave element-dependent
failure predicates and combinations with additional draws open.

From `properties/`, the following generated 216 varied-budget programs
across eighteen families on SBCL 2.5.2. All matched.

```bash
families=()
for f in counted-{draws,filter,zero,one,two,filter-window,three,three-wide,four,five,six,seven,eight,nine,ten,continuation,exact-length} sized-draws; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --seed 1452010 --cases 12 --vary-budget \
  --out /tmp/sbcl-counted.json --worker ../implementations/sbcl/worker.sh
```

### IP addresses and UUIDs

`ip-addresses` produces dotted decimal IPv4 strings or IPv6 strings with
eight zero-padded hexadecimal groups. Request `:version 4` or `:version 6`
to choose one family. With no version the generator chooses either family.
An IPv4 network takes an aligned unsigned 32-bit base and a prefix from
0 through 32. Its range includes both endpoints.

`uuids` returns a lowercase hyphenated UUID. A version from 1 through 5
sets the version and variant bits. Without a version, the nil UUID is
excluded by default. Use `:allow-nil t` with no version to enable it.

```lisp
(let ((addresses (ip-addresses :base #xc0000200 :prefix 31))
      (ids (uuids :version 4)))
  (check (lambda ()
           (assert (member (draw addresses) '("192.0.2.0" "192.0.2.1") :test #'equal))
           (assert (char= #\4 (char (draw ids) 14))))
         :seed 1452039 :test-cases 128))
```

From the properties directory run the four-family comparison.

```sh
python differential.py --family ipv4 --family ipv4-boundaries --family ipv6 \
  --family uuid --cases 128 --vary-budget --seed 1452039 \
  --out /tmp/sbcl-addresses.json --worker ../implementations/sbcl/worker.sh
```

All 512 varied-budget cases matched on SBCL 2.5.2. The [native tests](tests.lisp)
also cover three reduced mutation regressions, constrained address replay,
invalid networks, the nil UUID and UUID bit masks. General shrinking for
predicates on these strings remains open.

### Byte strings and Unicode

`(byte-strings 255 257)` draws a vector of unsigned octets. `(text 1 8)`
draws a Lisp string of one to eight Unicode scalar values. Supply
`:alphabet "a🙂a"` to limit choices to two distinct scalars.
`(characters :codec "ascii" :exclude-characters "Z")` draws a one-character
string. The other filters are `:min-codepoint`, `:max-codepoint` and
`:include-characters`. The default domain excludes surrogates.

SBCL 2.5.2 passed 128 generated size and domain checks and matched
480 fresh histories across ten families. Standalone failure replay matched
320 probes including raw and compressed envelopes and rejection of
missing final choices. A native test replays an octet vector and a
string with a supplementary scalar and NUL. A passing predicate on the
same tape is rejected as a stale failure. General byte and text
shrinking remains open.

To repeat from `properties/` with the pinned oracle environment, run

```bash
families=()
for name in binary byte-lengths byte-plateau string-boundaries alphabet alphabet-order text unicode unicode-seams character-filters; do
  families+=(--family "$name")
done
python differential.py "${families[@]}" --cases 48 --vary-budget --seed 1452058 \
  --out /tmp/sbcl205.json --worker ../implementations/sbcl/worker.sh
python address_replay.py reports/clojure-sized.json --out /tmp/sbcl-sized-replay.json \
  --worker sbcl ../implementations/sbcl/worker.sh
```

## Floating-point generation and replay

Use `(floats :width 32 :min -1 :max 1)` for binary32 values between
inclusive endpoints. The result is a Common Lisp double float widened
after rounding. `(floats)` draws from the full binary64 domain, including
infinities and NaNs. Finite bounds must be representable at the chosen
width.

```lisp
(let* ((gen (floats :width 32))
       (property (lambda () (draw gen) (fail)))
       (failure (check property :seed 9 :test-cases 1)))
  (assert (string= "AAEAAAACNQXqTEdiT84=" (failure-blob failure)))
  (replay property (failure-blob failure)))
```

Here the negative raw value overflows binary32. Its mantissa maps to a
positive finite result with widened bits `47ed891d20000000`. Changing
the minimum to zero rejects this tape, even though the public draw is
positive. Replay checks the original choice. The native tests also
change the predicate to pass and require rejection of the stale failure.
Single floats are confirmed and replayed without minimization.

From `properties/` with the pinned oracle environment, run

```bash
families=()
for name in float32 float64 float-adjacent float-bounds float-extremes float-fraction float-normal-seam float-subnormal float-zero; do
  families+=(--family "$name")
done
python differential.py "${families[@]}" --cases 32 --vary-budget --seed 1452091 \
  --out /tmp/sbcl-floats.json --worker ../implementations/sbcl/worker.sh
python address_replay.py reports/rust-floats.json --out /tmp/sbcl-float-replay.json \
  --worker sbcl ../implementations/sbcl/worker.sh
python float_bounds.py --out /tmp/sbcl-bounds.json --worker sbcl ../implementations/sbcl/worker.sh
```

On SBCL 2.5.2 with hegeltest 0.6.1 and libhegel 0.53.8, all 288
varied-budget histories matched. The worker passed 864 replay probes
with both envelope forms and 36 paired boundary and exclusion checks.
The standalone verifier matched 739 histories, 25,261 callbacks and
198 replays with no skips.

The first sampler accepted signed zero outside one-sided ranges.
After fixing that, eight generated cases still diverged at tiny
binary64 endpoints. The reduced case at seed 15605416940912657661
and budget 1 had bounds `5e-324` and `4.4e-323`. SBCL read the upper
bound as `4e-323`. Rounding the JSON decimal directly to subnormal
units fixed the bound and the first draw.

### Text after the last draw

A V1 tape can end with unused text containing a surrogate or a value
above U+10FFFF. The decoder preserves these 32-bit words as an opaque
field. Consuming the field as a string fails. A truncated field makes
the whole tape invalid, even when unused. The native tests cover both
cases and verify a lossless round trip of the unused bytes.

## Replay a shorter shopping list

The recording below holds prices 2, 3 and 7. Ask for only two prices.
Their sum is 5, so the assertion fails exactly at its boundary.

```sh
echo '{"op":"replay","program":{"kind":"list","lo":0,"hi":7,"minimum":2,"maximum":2,"fail_at":5},"blob":"AAMAAAAACgEAAAACAAoBAAAAAwAKAQAAAAc="}' | ./worker.sh
```

Expect `"draws":[[2,3]]` and the shorter recording
`AAIAAAAACgEAAAACAAoBAAAAAw==`. Set both lengths to 1. The sum is now 2
and the property passes. The [regression test](prefix-tests.lisp)
checks every length from three down to zero. A fresh search still needs
a reducer for that shape. Replay reads saved choices directly.

## When does a stop become a required item?

Imagine a bank statement with two entries, a $3 debit and a $5 deposit.
The recording asks to stop before each entry. The minimum number of
entries decides which stops the reader can honor.

| Minimum | Before −3 | Before +5 | Balance | Balance below zero? |
| ---: | --- | --- | ---: | --- |
| 1 | Keep going | Stop | −3 | Yes |
| 2 | Keep going | Keep going | +2 | No |

Check the claim that the balance stays negative. Run both minimums
against the same recording.

```sh
for minimum in 1 2; do
  printf '%s\n' '{"op":"replay","blob":"AAUAAAABAAAKAQAAAP0BAAAKAQAAAAUBAA==","program":{"kind":"list","lo":-5,"hi":5,"minimum":'"$minimum"',"maximum":3,"fail_at":0}}'
done | ./worker.sh
```

The first response passes with `[-3]`. The second fails with `[-3, 5]`.
Find the Boolean just before `5` in the second response. Its
`was_forced` flag tells you why the reader kept going.

## Which prices belong to the receipt?

A cashier reads two prices from a tape containing `[2, 3, 4, 8]`.
The two return values from `draw-counted` keep the quantity separate
from the vector of prices. Try this callback with the saved tape.

```lisp
(flet ((over-budget ()
         (multiple-value-bind (n prices) (draw-counted 8 :sized t)
           (declare (ignore n))
           (when (>= (reduce #'+ prices :initial-value 0) 7) (fail)))))
  (replay #'over-budget "AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="))
```

The two prices total seven. The spare 8 stays unread. An empty receipt
has a total of zero thanks to `:initial-value`.

## Keep the first failing total

Can three prices add up to 13 if each price is at most ten? Run
one case with shrinking disabled, then share the ten across the basket.

```lisp
(flet ((basket (shared)
         (check (lambda ()
                  (multiple-value-bind (n prices) (draw-counted 10 :sized shared)
                    (declare (ignore n))
                    (when (>= (reduce #'+ prices :initial-value 0) 13) (fail))))
                :seed 275 :test-cases 1 :shrink nil)))
  (values (failure-values (basket nil)) (basket t)))
```

You get `(3 7 3 3)` and `:pass`. The leading 3 counts the prices.
Only 7, 3 and 3 contribute to the total. Sharing the ten caps each
price at three, so the second run passes.

## Keep one price

A basket of free samples should cost zero. Seed 38 gives three prices,
1, 10 and 4. Keeping just the first item still breaks the rule.

```lisp
(let ((result (check (lambda ()
                       (let ((prices (nth-value 1 (draw-counted 10))))
                         (when (plusp (reduce #'+ prices :initial-value 0)) (fail))))
                     :seed 38 :test-cases 1 :shrink t)))
  (failure-values result))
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

```lisp
(let ((result (check (lambda ()
                       (when (>= (reduce #'+ (nth-value 1 (draw-counted 10)) :initial-value 0) 0)
                         (fail)))
                     :seed 275 :test-cases 1 :shrink t)))
  (failure-values result))
```

The result is `(0)`, a zero count with no prices.
