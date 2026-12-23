# More examples

## How do you generate a valid index?

<!-- example:dependent-index:2 -->

### Motivation

Drawing a size and an index independently can test the error path more often than a successful lookup.

### The property

For each size from one to eight, draw an index from zero through the size minus one. Looking up that position must return the stored item.

### Implementation

Open [examples/index.clj](index.clj) after completing setup in the manual.

```clojure
(require '[hegel-clj.core :as h] '[hegel-clj.generator :as g])

(def result
  (h/test! {:seed 7 :test-cases 64}
    (h/let [size (g/long 1 8)
            ;; The preceding binding supplies the inclusive upper bound after dec.
            i (g/long 0 (dec size))]
      (assert (= :item (get (vec (repeat size :item)) i))))))
(prn (:status result) (-> result :failures first :draws))
```

### Run it

```sh
java -cp 'src:../src:../build/deps/*' clojure.main examples/index.clj
```

Expect `:passed nil` after 64 lookups.

### Break it

Replace `(dec size)` with `size` and rerun. Expect `:failed {"size" 1, "i" 1}`. Restore the original bound.

### Understand the result

Both endpoints are included. At size one, the changed generator can ask for position one. Only position zero exists.

### Explore further

A constant sequence hides a lookup that always returns the first item. Store the position at each index and compare the retrieved value with the drawn index.
