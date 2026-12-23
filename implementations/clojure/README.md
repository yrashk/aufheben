# Clojure

<!-- manual:2 -->

A printer numbers labels from one, while a vector indexes them from zero. Check that converting between the two keeps every label within reach.

## Set up

Use JDK 21, curl and `sha256sum` on Linux. The setup script fetches Clojure 1.12.6 and its supporting jars on the first run. Start at the repository root.

```sh
cd implementations/clojure
sh test.sh
```

## Write a property

Create `labels.clj`.

```clojure
(require '[hegel-clj.core :as h] '[hegel-clj.generator :as g])

(def result
  (h/test! {:seed 7 :test-cases 64}
    ;; Only the label is generated. The index follows from it.
    (h/let [label (g/long 1 100)
            index (dec label)]
      (assert (<= 0 index 99)))))
(prn (:status result) (-> result :failures first :draws))
```

`h/let` draws `label` from 1 through 100, then computes `index` using ordinary Clojure. The chained comparison checks both ends of the vector.

## Run it

```sh
java -cp 'src:build/deps/*' clojure.main labels.clj
```

Expect `:passed nil`. The second value is `nil` because no case failed.

## See it fail

Change `(dec label)` to `(- label 2)` and run again. The result is `:failed {"label" 1}` because label 1 maps to index −1. Restore `(dec label)`.

## Try it yourself

Check the reverse conversion by adding `(assert (= label (inc index)))` after the first assertion.

## Test a function

Create `parcels.clj`. A box holds twelve labels. Check that your packing calculation uses enough boxes and leaves fewer than twelve places empty.

```clojure
(require '[hegel-clj.core :as h] '[hegel-clj.generator :as g])

(defn boxes [n]
  (quot (+ n 11) 12))

(def result
  (h/test! {:seed 7 :test-cases 64}
    ;; Generate the item count once so capacity and spare space describe the same order.
    (h/let [n (g/long 0 120)
            spare (- (* 12 (boxes n)) n)]
      (assert (<= 0 spare 11)))))
(prn (:status result) (-> result :failures first :draws))
```

```sh
java -cp 'src:build/deps/*' clojure.main parcels.clj
```

Expect `:passed nil`. Replace `11` with `12` inside `boxes` and rerun. Zero labels now require one box, leaving twelve empty places. Restore `11`.

## What could still pass?

Packing counts say nothing about label order. When you implement the packing step, concatenate the contents of the boxes and compare them with the original sequence, including duplicate labels.

## Repeat a failure

Keep the failing edit, seed `7` and `:test-cases 64`, then rerun the same command. To repeat only the failing draw, save `(-> result :failures first :reproduce-blob)` and use `{:reproduce-failure saved}` as the options to `h/test!`, binding `saved` to that string. The runner has no persistent example database. Keep the string yourself if you want it after the process exits.
