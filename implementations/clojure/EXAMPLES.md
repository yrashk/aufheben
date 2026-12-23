# More examples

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

### Unused text on a scalar tape

`AAIAAAAAAAAEAQAAAADYAAA=` contains a zero followed by a single
text word, 0xD800. Replaying just the integer succeeds. The returned
tape includes only the zero. A text draw at the next position rejects
the surrogate. Removing one byte from the text word invalidates even
the integer-only replay, since every declared record must be complete.
Both frontends use the same decoder and test these cases alongside
words 0x110000 and 0xFFFFFFFF.
