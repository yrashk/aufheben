# Clojure with adapted macros

<!-- manual:1 -->

A color channel fits in a byte. Split it into two hexadecimal digits and check that combining them preserves every bit.

## Set up

Use JDK 21, curl and `sha256sum` on Linux. The setup script fetches Clojure 1.12.6 and its supporting jars on the first run. Put this directory’s `src` first on the classpath to select the adapted macros. Start at the repository root.

```sh
cd implementations/clojure/adapted
sh ../test.sh
```

## Write a property

Create `color.clj`.

```clojure
(require '[hegel-clj.core :as h] '[hegel-clj.generator :as g])

(def result
  (h/test! {:seed 7 :test-cases 64}
    (h/let [channel (g/long 0 255)
            high (bit-shift-right channel 4)
            low (bit-and channel 15)]
      (assert (= channel (+ (* 16 high) low))))))
(prn (:status result) (-> result :failures first :draws))
```

`h/let` draws `channel` from 0 through 255. The other bindings compute the high and low digits. The assertion converts them back to a single number.

## Run it

```sh
java -cp 'src:../src:../build/deps/*' clojure.main color.clj
```

Expect `:passed nil`. The second value is `nil` because no case failed.

## See it fail

Replace `15` with `7` in the mask and rerun. The result is `:failed {"channel" 8}`. The mask now keeps only three bits, so 8 comes back as zero. Restore `15`.

## Try it yourself

Add `(assert (<= 0 high 15))` beside the first assertion, then check `low` the same way.

## Test a function

Create `channel.clj`. A color adjustment can overshoot the channel range. Test a function that clips the value before display.

```clojure
(require '[hegel-clj.core :as h] '[hegel-clj.generator :as g])

(defn clamp [x]
  (max 0 (min 255 x)))

(def result
  (h/test! {:seed 7 :test-cases 64}
    (h/let [x (g/long -300 500)]
      (assert (<= 0 (clamp x) 255)))))
(prn (:status result) (-> result :failures first :draws))
```

```sh
java -cp 'src:../src:../build/deps/*' clojure.main channel.clj
```

Expect `:passed nil`. Change the upper limit in `clamp` to `256` and rerun. Input 256 now produces an invalid channel. Restore `255`.

## What could still pass?

Returning 128 for every channel would satisfy the range check. Require the result to equal the input for values from 0 through 255, then check both saturated ends at −1 and 256.

## Repeat a failure

Keep the failing edit, seed `7` and `:test-cases 64`, then rerun the same command. To repeat only the failing draw, save `(-> result :failures first :reproduce-blob)` and use `{:reproduce-failure saved}` as the options to `h/test!`, binding `saved` to that string. The runner has no persistent example database. Keep the string yourself if you want it after the process exits.
