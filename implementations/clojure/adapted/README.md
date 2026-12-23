# Clojure frontend adaptation

## Catch an inclusive endpoint

Draw from 126 through 127. The assertion accepts 126 and deliberately excludes
the other legal value.

```clojure
(require '[hegel-clj.core :as h] '[hegel-clj.generator :as g])
(h/test! {:seed 42 :test-cases 32}
  (h/let [x (g/long 126 127)]
    (assert (< x 127))))
```

### What to expect

A draw of 127 raises an assertion error. Change `<` to `<=` to include the
upper endpoint.

---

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

For a REPL, start in `implementations/clojure` after the tests and run
`java -cp 'adapted/src:src:build/deps/*' clojure.main`. The adapted sources
must precede the shared sources.

The native subset covers scalar draws, bounded and unique vectors, sets,
filtering, tuples, alternatives, positional collections, selected settings,
scalar and integer vector shrinking and replay. See the [shared examples](../README.md#sampling-positions)
and [cross-language checks](../../../properties/README.md#clojure-vectors-and-finite-maps). Stateful tests, target search, databases and the
complete upstream generator catalog remain open. See the [local guide](../README.md)
for shared engine limits.

The additional [counted integer API](../README.md#counted-integer-draws)
invokes this frontend’s native `draw!` for each choice. It shares the
counted reducer and JSON worker with the independent Clojure frontend.

The retained macros also accept the [shared address and UUID generators](../README.md#addresses-and-uuids).
The extension uses the same Clojure choice stream as the other native generators.

Both frontends use the same [byte and Unicode generators](../README.md#byte-arrays-and-unicode).
