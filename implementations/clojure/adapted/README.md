# Clojure frontend adaptation

## Catch an inclusive endpoint

Does the generator include its upper endpoint? Start in
`implementations/clojure`. Run `sh adapted/test.sh` once, then start
`java -cp 'adapted/src:src:build/deps/*' clojure.main`. Putting
`adapted/src` first selects the adapted macros.

[Test the adapted macros](#test-the-adapted-macros)

```clojure
(require '[hegel-clj.core :as h] '[hegel-clj.generator :as g])
(def result
  (h/test! {:seed 42 :test-cases 32}
    (h/let [x (g/long 126 127)]
      (assert (< x 127)))))
(:passed? result)
(-> result :failures first :draws)
```

### What to expect

The last two forms return `false` and `{"x" 127}`. The generator includes
both endpoints. The runner captures the assertion error in the result map.

Change `<` to `<=` and evaluate the forms again. Both inputs now pass,
so you get `true` and `nil` respectively.

---

## Test the adapted macros

The adapted entry point runs upstream property macros on a Clojure engine.
Only the separate upstream test environment loads dev.hegel or libhegel.
Use one frontend per process. From the repository root run

```sh
sh implementations/clojure/adapted/test.sh
implementations/clojure/adapted/worker.sh ../../fixtures
```

The first command checks both frontends, five selected upstream tests,
the adapted classpath, passing and failing report capture, and exhaustion.
The second runs the adapted verifier alone after dependency setup.
Omit the fixture argument for JSON lines.

The native subset covers scalar draws, bounded and unique vectors, sets,
filtering, tuples, alternatives, positional collections, selected settings,
scalar and integer vector shrinking and replay. See the [shared examples](../README.md#sampling-positions)
and [cross-language checks](../../../properties/README.md#clojure-vectors-and-finite-maps). Stateful tests, target search, databases and the
complete upstream generator catalog remain open. See the [local guide](../README.md)
for shared engine limits.

Try the [receipt example](../README.md#sum-the-two-prices) to replay a sum check.

The additional [counted integer API](../README.md#counted-integer-draws)
invokes this frontend’s native `draw!` for each choice. It shares the
counted reducer and JSON worker with the independent Clojure frontend.

The retained macros also accept the [shared address and UUID generators](../README.md#addresses-and-uuids).
The extension uses the same Clojure choice stream as the other native generators.

Both frontends use the same [byte and Unicode generators](../README.md#byte-arrays-and-unicode).
