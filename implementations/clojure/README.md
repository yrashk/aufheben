# Native Clojure generators and property tests

## Find the first failing even number

Which even number breaks the rule that every even byte is less than 17?
Start in `implementations/clojure`. Run `./test.sh` once to fetch and verify
the jars, then open a REPL with `java -cp 'src:build/deps/*' clojure.main`.

[Prepare the JVM](#prepare-the-jvm)

```clojure
(require '[hegel-clj.core :as h] '[hegel-clj.generator :as g])
(defn property [opts]
  (h/test! opts
    (h/let [x (g/long 0 255)]
      (h/assume! (even? x))
      (assert (< x 17)))))
(def failure (first (:failures (property {:seed 7 :test-cases 64}))))
(:draws failure) ;; {"x" 18}
(def replay (property {:reproduce-failure (:reproduce-blob failure)}))
(-> replay :failures first :draws)
```

### What to expect

Both lookups return `{"x" 18}`. The runner discards 17 because it is odd,
and 16 still passes. The second lookup comes from replaying the saved choices.

Try removing `(h/assume! (even? x))` and evaluating the forms again.
Now 17 is a legal input and the smallest failure.

---

## Prepare the JVM

**From scratch.** This frontend independently implements part of an existing API.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

The Clojure engine runs on the JVM with Clojure alone. It owns the case
streams, integer sampling, rejection loop, scalar and vector reducers and blob codec.
Only the verifier and JSON-lines worker use data.json. The
[original binding](https://github.com/aphyr/hegel-clj/tree/6da98b8c715140eab3d84114f5d5fed25f62abc5)
by Kyle Kingsbury is EPL-2.0 or GPL-2.0-or-later with Classpath exception.
This independent implementation targets its public API. The [adapted frontend](adapted/README.md) retains upstream macro code. See the
[Hegel notice](LICENSE.hegel) for the engine algorithms and the separate
[original baseline](../../baselines/reports/clojure.json) for Java-backed results.

Run with JDK 21, curl and sha256sum. The first command downloads four
checksum-pinned jars to build/deps and works offline once cached.

```bash
./test.sh
./upstream.sh
```

On Clojure 1.12.6 and OpenJDK 21.0.13 the native suite passed 536 assertions,
739 complete fixture runs (25,261 callbacks) and 198 separate failure replays
with no skips. The optional upstream script downloads
the pinned generator test source into build/, verifies its hash and runs
the original filter, just, sampled-from, boolean and integer test forms with local imports.
The clojure.test integration suppresses intermediate reports, so the summary
counts only one direct assertion across these five tests. It checks 34
true values among 1,000 samples at seed 28 and probability 3/100.
The full upstream suite still requires other APIs and Java classes.

Supported settings are seed, test-cases, reproduce-failure and filter
suppression. The local :observe hook exposes callback events.
The worker uses g/wide-integer for bounds outside signed long. It supports
booleans, weighted booleans, integer and affine draws, filtering, tuples,
alternatives, recursive trees, bounded vectors, unique vectors, sets, positional collections
and dependent draws. Shrinking checks cover counted sequences, scalar choices, fixed pairs
and variable integer vectors with a sum threshold. Other failures
receive confirmation and final replay without general shrinking. Unbounded collections, general float shrinking, state machines, statistics,
database, targeting, multiple failures, unsupported settings and complete
exception/report compatibility remain open.

## Differential checks

From properties/ with the pinned Python oracle, use Bash for brace expansion.

```bash
w=../implementations/clojure/worker.sh
python recheck.py reports/clojure-{int32,scalars}.json reports/ocaml-{scalars,scalars-before,shrink,shifted-divisible,shifted-divisible-second}.json --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
python differential.py --family boolean --family probability-mantissa --family probability-neighbors --family probability-half --family integer --family integer-tails --family integer-landmarks --family unsigned64 --family bigint --family shifted-divisible --family mapped-window --family exhausted --family sparse --cases 64 --vary-budget --seed 17369450835867029503 --out /tmp/clojure-scalars.json --worker "$w"
python differential.py --family int32-window --cases 160 --vary-budget --seed 12733984061421979366 --out /tmp/clojure-int32.json --worker "$w"
# Deliberate corruption, expect a nonzero exit
python differential.py --family integer --cases 16 --seed 47213938 --control --out /tmp/clojure-negative.json --worker "$w"
```

The combined recheck matched 5,456 generated inputs and one reduced case.
Mixed replay passed 21 raw and 43 compressed programs plus malformed and
prefix controls. The forced-flag control detected all 12 affected cases
and reduced the first to 0…5. See [F75 and F76](https://yrashk.com/aufheben/findings.html#F75).

### Fixed vectors and pair shrinking

`(g/vector {:size 4} (g/long 0 2))` draws four elements without
continuation flags. Equal min-size and max-size have the same effect.
The native tests check the transition to copy mutations at seed 13.
Five attempts use the same source vector. Duplicate candidates advance
the stream even when the property never sees them.

The verified shrinking scope is a single vector of two integers in 0…hi
with a sum threshold. At seed 1, budget 128, hi 9 and threshold 12, two
attempts interrupt the draw. A later redistribution reaches [3 9].
The property checks the final vector and replays its blob for 16 seeds.
Larger fixed vectors have generation and replay coverage only. General nested shrinking remains open.

```bash
# From properties/
w=../implementations/clojure/worker.sh
python recheck.py reports/fixed-pair*.json reports/ocaml-pairs*.json --worker "$w"
python pair_replay.py reports/fixed-pair-wide.json --worker "$w"
python differential.py --family fixed-vector-copies --family fixed-pair-sum --family fixed-pair-bytes --family fixed-pair-wide --cases 96 --vary-budget --seed 14306929170858233653 --out /tmp/clojure-vectors.json --worker "$w"
```

Historical checks matched 1,216 generated inputs and three reduced witnesses.
Fourteen failures passed 42 prefix reproductions and 42 negative controls.
The [fresh campaign](../../properties/reports/clojure-vectors.json) matched
384 inputs. Original Rust and OCaml results are [separate](../../baselines/reports/vectors.json).

### Dependent integer draws

Two draws select the bounds of a third. After ten successful cases,
the engine samples pairs of integer choices. It checks the selected
intervals before choosing which value to copy. If copying an endpoint
collapses the final interval, the last draw must respect its new bounds.
Explicit replay rejects incompatible values. See the
[compact-interval checks](../../properties/README.md#compact-dependent-intervals)
and [F141](https://yrashk.com/aufheben/findings.html#F141).
This coverage concerns generation. General shrinking of dependent
failures remains open.

## Nested collections and replay

```clojure
(def field (g/one-of [(g/just 0) (g/sampled-from [1 2 3])]))
(h/sample {:seed 18 :test-cases 32}
          (g/vector {:min-size 1 :max-size 4}
                    (g/tuple field (g/boolean))))
```

Both frontends share the generator and runner namespaces. Each worker loads
its own property macros. The engine groups spans by generator shape so it
can copy a whole tuple or change the number of choices in a branch. A
generated prefix can be repaired or extended, while a replay must supply
compatible choices. The public vector and set generators require a size or
a maximum. Filtered draws interrupt after three rejected attempts. Unique
draws count duplicates and may interrupt before reaching the minimum.

From `properties/` use Bash with the pinned oracle, Racket and both workers.
The control command deliberately corrupts flags and should exit with status 1.

```bash
w=../implementations/clojure/worker.sh
wa=../implementations/clojure/adapted/worker.sh
python differential.py --family list --family list-boundaries --family list-precision --family list-saturation \
  --family fixed-vector-copies --family flags --family palette \
  --cases 128 --vary-budget --seed 8451721 --out /tmp/cl172a.json --worker "$w"
python differential.py --family affine-copies --family product --family tuple-copies --family records --family nested --family branch \
  --family alias-branches --family nested-alias-paths --family mixed-records --family nested-limits \
  --cases 128 --vary-budget --seed 8451722 --out /tmp/cl172b.json --worker "$wa"
python differential.py --family flatmap --family unique --family set --family unique-precision \
  --family unique-pressure --family filter --family filter-boundaries \
  --cases 64 --vary-budget --seed 8451723 --out /tmp/cl172c.json --worker "$w"
python recheck.py /tmp/cl172{a,b,c}.json reports/{clojure-flatmap-before,sbcl-records-before,sbcl-prefix-before,clojure-vectors,dependent-compact-before}.json \
  --worker "$w" --worker "$wa" --worker "racket ../implementations/racket/worker.rkt" --replay --check-fixed
python recheck.py reports/{erlang-sum-before,elixir-list-before,elixir-deletion-before,sum-continuation-before,sum-required-triples-before,sum-pairs-before,sum-triplets-fresh,java-sums-fixed,java-sum-bytes,elixir-scalars,haskell-scalars-third}.json \
  --replay-only --check-fixed \
  --worker "$w" --worker "$wa"
python differential.py --family discard --family dependent-pool --family fixed-pair-wide --family signed-endpoints \
  --cases 48 --vary-budget --seed 8451726 --out /tmp/cl172d.json --worker "$wa"
python recheck.py /tmp/cl172d.json --worker "$w" --worker "$wa" --replay --check-fixed
python differential.py --family list-saturation --family product \
  --cases 24 --vary-budget --seed 8451725 --control --out /tmp/cl172ctrl.json --worker "$wa"
python recheck.py /tmp/cl172ctrl.json \
  --worker "$w" --worker "$wa"
```

The first three campaigns matched 896, 1,280 and 448 programs. With
historical examples, both frontends and Racket matched 3,540 generated
inputs, ten reductions, 119 replays and 119 changed predicates each.
The fourth campaign added 192 programs, 31 replays and 31 changed
predicates on each Clojure path. Each Clojure worker
also matched 1,478 scalar and list failure replays and the complete passing
events and consumed tapes for 1,478 changed predicates. The replay-only
check skipped 2,627 nonfailures. The control detected 24 altered list flags
and 13 altered tuple flags. All 48 unmodified inputs and two reductions
matched on both paths.

## Sampling positions

Both Clojure frontends share these native generators. With the aliases
from the first example, try

```clojure
(h/sample 8 (g/permutation [:b :a :b]))
(h/sample 8 (g/subsequence {:size 2} [:b :a :b]))
(h/sample 8 (g/dictionary {:min-size 1} ["a/b" "b"] (g/boolean)))
```

The subsequence can include both copies of `:b`. Sorting the selected
positions restores source order. Dictionaries require distinct input
keys. The generator draws a value immediately after choosing each key
and stops when no keys remain.

## Reducing vector failures

```clojure
(h/test! {:seed 12128749746589158075N :test-cases 1}
  (h/let [xs (g/vector {:min-size 2 :max-size 10} (g/long 0 1))]
    (assert (zero? (reduce + xs)))))
```

The final vector is `[0 1]`. Two consecutive interrupted attempts each
consume `[true 1 true]` while trying to remove a required element.
The [comparison](../../properties/README.md#clojure-vectors-and-finite-maps)
checks every attempted change, independent replay and a changed threshold.
Evidence covers variable vectors with integer bounds starting at zero,
size minima through five and sum thresholds. Other predicates, larger
minima and nested reductions need additional testing.

### Repeated choices in required lists

The [larger minimum campaign](../../properties/README.md#required-list-elements-and-repeated-choices)
checks 88 generated programs and two reductions with three to five
required integers. All 90 traces, independent failure replays and
changed thresholds matched. The smallest examples include three
identical interruptions before the engine finishes shrinking.

### Forced decisions during replay

For a variable list with one or two elements, the tape `[false 1 true 1]`
replays two ones. The minimum forces the first continuation and the
maximum supplies the missing stop. A forced slot may hold a different
choice type and still advances the cursor. The worker emits the canonical
flags in its replay result. Optional slots must be Booleans, elements must
respect their bounds and truncated shrink candidates still interrupt.
See the [21 replay probes](../../properties/list_markers.py) for
[F220](https://yrashk.com/aufheben/findings.html#F220).

### Shrink order after a deletion

At seed 1451900 and budget 3, draw three to five integers between 0
and 3 and fail if their sum reaches 9. The [native regression](test/aufheben/properties.clj)
checks 198 callbacks. After accepting a deletion on callback 131,
the engine tries `[3, 0, 3]`. It reaches `[1, 1, 1]` five probes later.
The [saved programs](../../properties/README.md#checking-list-callbacks-across-workers)
also cover fixed pairs and cases where optional elements are necessary.

### Recursive generators

Both frontends expose `g/recursive`. The branch function receives a
generator for smaller children. These limits apply to each top-level draw.

```clojure
(def tree (g/recursive {:max-depth 5 :max-leaves 8}
                       (g/long 0 3) (fn [child] (g/tuple child child))))
(h/sample {:seed 0 :test-cases 1} tree)
```

The two frontends matched 604 saved binary tree programs and 96 fresh
ones with varied budgets. The [native tests](test/aufheben/properties.clj)
cover a discarded attempt and replay a failing tree against both the
original and a changed property. Ordinary replay choices require valid
tape slots. At the depth limit and after two completed retries, a forced
false decision replaces a stale slot or fills a missing one. General
tree shrinking remains open.

### Keep the first failing total

Can three prices add up to 13 if each price is at most ten? Run
one case with shrinking disabled, then share the ten across the basket.

```clojure
(require '[hegel-clj.core :as h] '[aufheben.tape :as tape])
(defn basket [shared?]
  (h/test! {:seed 275 :test-cases 1 :shrink? false}
    (assert (< (reduce +' 0 (h/draw-counted! 10 shared?)) 13))))
(tape/decode (get-in (basket false) [:failures 0 :reproduce-blob]))
(:status (basket true))
```

You get `[3 7 3 3]` and `:passed`. The leading 3 counts the prices.
Only 7, 3 and 3 contribute to the total. Sharing the ten caps each
price at three, so the second run passes.

### Keep one price

A basket of free samples should cost zero. Seed 38 gives three prices,
1, 10 and 4. Keeping just the first item still breaks the rule.

```clojure
(require '[hegel-clj.core :as h] '[aufheben.tape :as tape])
(def report
  (h/test! {:seed 38 :test-cases 1 :shrink? true}
    (assert (zero? (reduce +' 0 (h/draw-counted! 10 false))))))
(tape/decode (get-in report [:failures 0 :reproduce-blob]))
```

The result is `[1 1]`. One item costs one. Removing it
or changing its price to zero makes the check pass.

### Lower the first price

Run the [free sample check](#keep-one-price) again, changing seed
`38` to `275`. The prices are now 7, 3 and 3. The first reduction
leaves a single item priced at seven, recorded as `[1 7]`.
Changing the price to zero would make the basket free. The smallest
price that still breaks the rule is one.

### Shrink to an empty basket

Suppose a refund should have a negative total. Seed 275 gives three
prices, 7, 3 and 3. Even the empty basket breaks this rule because
its total is zero.

```clojure
(require '[hegel-clj.core :as h] '[aufheben.tape :as tape])
(def report
  (h/test! {:seed 275 :test-cases 1 :shrink? true}
    (assert (neg? (reduce +' 0 (h/draw-counted! 10 false))))))
(tape/decode (get-in report [:failures 0 :reproduce-blob]))
```

The result is `[0]`, a zero count with no prices.

### Sum the two prices

Load the native namespaces and run the sum check on a saved receipt.

```clojure
(require '[hegel-clj.core :as h] '[aufheben.tape :as tape])
(def saved (tape/encode [2 3 4 8]))
(def result
  (h/test! {:reproduce-failure saved}
    (let [total (reduce +' 0 (h/draw-counted! 8 true))]
      (assert (< total 7)))))
(tape/decode (get-in result [:failures 0 :reproduce-blob]))
```

You get `[2 3 4]`. The leading 2 selects the next two prices. Only 3 and
4 enter the sum. The spare 8 disappears from the new receipt. The strict
limit of seven fails. Change it to eight and replay reports `:error`
because the original failure no longer reproduces.

### Counted integer draws

Both frontends provide `h/draw-counted!`. The first draw is the number
of elements from zero through the maximum. The function returns a vector
of the following integers. With the optional second argument set to true,
each element is bounded by the maximum divided by the count, rounded
down. The observer sees each draw separately, including the count.

```clojure
(defn check-length [opts]
  (h/test! opts
    (let [xs (h/draw-counted! 10 true)]
      (assert (< (count xs) 3)))))
(def result (check-length {:seed 55 :test-cases 12}))
(check-length {:reproduce-failure (get-in result [:failures 0 :reproduce-blob])})
```

At seed 55 the first failing draw has eight elements. The runner makes
387 callbacks through the final replay of count three and three zeroes.
A changed predicate that accepts the example produces `:error` from the
public reproduction call. The JSON worker exposes the passing event and
the consumed tape for the corresponding changed-predicate probe.

The counted reducer handles a standalone draw starting at zero. Tests
exercise predicates on the count, including filtered failure windows with
a maximum through ten, and zero minima with a maximum through 65.
General reductions of arbitrary predicates on the elements remain open.

**How big is a recording of 1,024 readings?** The answer depends on
the values. In the [long recording test](test/aufheben/properties.clj), 1,012 readings need
two bytes and 12 need one. Add the count and the format’s headers and
the recording reaches exactly 8,192 bytes before compression. This is
the largest body the native writer compresses with the reference
algorithm. Larger bodies can produce different bytes.

The independent frontend matched 216 fresh varied-budget programs and
the adaptation matched 360 at a separate seed. Each passed 1,457 replay
checks including 128 changed predicates and 128 removed predicates.
From `properties/` with the oracle environment active, run

```bash
w=../implementations/clojure/worker.sh
a=../implementations/clojure/adapted/worker.sh
families=()
for f in counted-{draws,filter,zero,one,two,filter-window,three,three-wide,four,five,six,seven,eight,nine,ten,continuation,exact-length} sized-draws; do
  families+=(--family "$f")
done
python differential.py --seed 1452008 --cases 12 --vary-budget "${families[@]}" --out /tmp/clj.json --worker "$w"
python differential.py --seed 1452009 --cases 20 --vary-budget "${families[@]}" --out /tmp/clj-adapted.json --worker "$a"
python counted_replay.py reports/counted-replay.json --worker "$w" --worker "$a"
```

### Addresses and UUIDs

`(g/ipv4)`, `(g/ipv6)` and `(g/ip-address)` produce JVM address objects.
`(g/ipv4 0xc0000200 24)` includes both endpoints of the network.
`(g/uuid {:version 4})` generates a java.util.UUID. Versions 1 through 5
are supported. Only an unversioned UUID may use `{:allow-nil? true}`.

Both frontends share these generators. The native tests check subnet
membership, bit fields and a version change on the same tape. The
[initial campaign](../../properties/reports/clojure-addresses-before.json)
exposed a name collision with `g/long`. After qualifying the numeric cast
all 128 varied-budget programs matched on the adapted path. General
address shrinking remains unverified.

### Byte arrays and Unicode

`(g/binary {:min-size 2 :max-size 5})` returns a fresh JVM byte array.
`(g/text {:alphabet "a🙂" :max-size 4})` counts Unicode scalars.
`(g/characters {:codec "ascii" :minimum 65 :maximum 90 :exclude "Q"})`
draws one scalar as a string. An empty alphabet with zero minimum returns
the empty string and consumes no choice.

Both paths passed 27 native tests with 464 assertions each and verified
707 runs, 24,237 calls and 198 replays with 32 skips. The independent
frontend matched 320 fresh cases at seed 1452051. This covers generation
and selected tape tests. General string shrinking remains open.

## Floating-point draws and replay

Use `(g/float -1 1)` for a JVM Float or `(g/double {:nan? false :infinity? false})`
for a finite Double. The generators support inclusive bounds and
`:exclude-min?` and `:exclude-max?`. Both frontends share the Clojure sampler.
The worker calls `g/floating` directly to compare a widened result without
losing binary64 NaN payloads through JVM Float conversion. The tape stores
the raw choice before width conversion. For example, the seed 9 unbounded
binary32 failure `AAEAAAACNQXqTEdiT84=` replays with a positive public value
despite the negative choice. The native test changes the predicate and
requires replay to fail.

Run `./worker.sh ../../fixtures` and `./adapted/worker.sh ../../fixtures`.
Each runs 28 tests with 473 assertions and verifies 739 histories, 25,261
callbacks and 198 failure replays with no skips. The older partial counts
above describe earlier runs.

## Cloned streams

`(h/clone!)` creates a child during a callback. Pass an existing child
to `h/clone!` to create a grandchild. Draw with `(h/draw! child nil gen)`.
Children share the callback lifetime. Each owns a stream seeded with
four parent words and inherits the parent weights. Its tape slot is
reserved at creation even if a sibling draws first.

The two workers use the same nested tape and reducer. The reducer handles
a chain ending in an integer or a bounded pair, and two siblings drawing
one integer each. Arbitrary interleaving is tested with shrinking disabled.
A missing choice interrupts a draw and records zero-length spans. The
regression with first interval [0, 0] and second interval [0, 127] checks
that the fixed first coordinate still allows probes on the second.

On OpenJDK 21.0.13 both workers passed 30 tests with 482 assertions,
739 frozen runs, 25,261 callbacks and 198 independent replay checks.
Seed 1452107 exercised 12 programs in each of the 26 clone families.
The 220 failing programs yielded 1,533 schedule and domain edits on
each path, including 79 rescheduled pairs of independent draws.

### Unused text on a scalar tape

`AAIAAAAAAAAEAQAAAADYAAA=` contains a zero followed by a single
text word, 0xD800. Replaying just the integer succeeds. The returned
tape includes only the zero. A text draw at the next position rejects
the surrogate. Removing one byte from the text word invalidates even
the integer-only replay, since every declared record must be complete.
Both frontends use the same decoder and test these cases alongside
words 0x110000 and 0xFFFFFFFF.
