# Native Clojure scalar subset

The Clojure engine runs on the JVM with Clojure alone. It owns the case
streams, integer sampling, rejection loop, scalar reducer and blob codec.
Only the verifier and JSON-lines worker use data.json. The
[original binding](https://github.com/aphyr/hegel-clj/tree/6da98b8c715140eab3d84114f5d5fed25f62abc5)
by Kyle Kingsbury is EPL-2.0 or GPL-2.0-or-later with Classpath exception.
This independent implementation targets its public API. See the
[Hegel notice](LICENSE.hegel) for the engine algorithms and the separate
[original baseline](../../baselines/reports/clojure.json) for Java-backed results.

```clojure
(require '[hegel-clj.core :as h] '[hegel-clj.generator :as g])
(defn property [opts]
  (h/test! opts
    (h/let [x (g/long 0 255)]
      (h/assume! (even? x))
      (assert (< x 17)))))
(def failure (first (:failures (property {:seed 7 :test-cases 64}))))
(:draws failure) ;; {"x" 18}
(property {:reproduce-failure (:reproduce-blob failure)})
```

Run with JDK 21, curl and sha256sum. The first command downloads four
checksum-pinned jars to build/deps and works offline once cached.

```bash
./test.sh
./upstream.sh
```

On Clojure 1.12.6 and OpenJDK 21.0.13 the native suite passed 87 assertions,
398 complete fixture runs (13,587 callbacks) and 134 separate failure replays.
341 unsupported runs were skipped. The optional upstream script downloads
the pinned generator test source into build/, verifies its hash and runs
the original just, boolean and integer test forms with local imports.
The clojure.test integration suppresses intermediate reports, so the summary
counts only one direct assertion across these three tests. It checks 34
true values among 1,000 samples at seed 28 and probability 3/100.
The full upstream suite still requires other APIs and Java classes.

Supported settings are seed, test-cases, reproduce-failure and filter
suppression. The local :observe hook exposes callback events.
The worker uses g/wide-integer for bounds outside signed long. It supports
boolean, weighted, integer and affine programs plus mixed scalar tuple
replay. Exact shrinking covers a single integer choice. Other failures
receive confirmation and final replay without general shrinking. Collection
mutation, floating-point and text generators, state machines, statistics,
database, targeting, multiple failures, unsupported settings and complete
exception/report compatibility remain open.

## Differential checks

From properties/ with the pinned Python oracle, use Bash for brace expansion.

```bash
w=../implementations/clojure/worker.sh
python recheck.py reports/clojure-*.json reports/ocaml-{scalars,scalars-before,shrink,shifted-divisible,shifted-divisible-second}.json --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
python differential.py --family boolean --family probability-mantissa --family probability-neighbors --family probability-half --family integer --family integer-tails --family integer-landmarks --family unsigned64 --family bigint --family shifted-divisible --family mapped-window --family exhausted --family sparse --cases 64 --vary-budget --seed 17369450835867029503 --out /tmp/clojure-scalars.json --worker "$w"
python differential.py --family int32-window --cases 160 --vary-budget --seed 12733984061421979366 --out /tmp/clojure-int32.json --worker "$w"
# Deliberate corruption, expect a nonzero exit
python differential.py --family integer --cases 16 --seed 47213938 --control --out /tmp/clojure-negative.json --worker "$w"
```

The combined recheck matched 5,456 generated inputs and one reduced case.
Mixed replay passed 21 raw and 43 compressed programs plus malformed and
prefix controls. The forced-flag control detected all 12 affected cases
and reduced the first to 0…5. See [F75 and F76](../../FINDINGS.md#f75-clojure-replay-can-start-at-the-correct-value-by-chance).
