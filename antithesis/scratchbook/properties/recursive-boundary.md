# recursive-boundary — Shrinking a discarded branch moves the next draw

**Safety and reachability, high confidence.** A recursive value and its
following draw can stay identical while shrinking changes what replays
after an arity edit. The [assertion scan](../existing-assertions.md)
and `properties/README.md:3311–3331` cover binary replay without shrinking.
`implementations/python/tests/test_generators_recursive.py:67–87`
checks shrinking and retries separately. The missing assertion couples a
discarded attempt, a suffix predicate, shrink observations and edited replay.

## Small witness

I ran hegeltest 0.6.1 with libhegel 0.53.8, seed 4, one case, database
disabled, and generate with or without shrink. Use
`HEGEL_EXPERIMENTAL_OBSERVABILITY_CHOICES=1` and observe both phases.

```python
def prop(tc):
    tree = tc.draw(g.recursive(g.just(1), lambda c: g.tuples(*([c] * width)),
                               max_depth=1, max_leaves=1))
    bit = tc.draw(g.booleans())
    completed.append((tree, bit))
    if bit == trigger:
        raise ValueError(tree, bit)
```

For width 2 and trigger True, generation records Boolean values 100001
in `AAYAAAABAQEAAQABAAEAAQE=`. The two depth-one branch decisions are
forced false. The second leaf exceeds the cap. Retry selects a leaf, the
recursive generator finishes, and the trailing Boolean is true. Constraint
probabilities are 1/3, 0, 0, 1/5, 1/2, 1/2. See pinned Python
`hegel/generators/recursive.py:45–54,80–99` for branch selection, leaf
accounting and retry. Without shrinking six completed calls return (1, True).

With shrinking, completed calls all draw leaf 1 and the suffix sequence is
11111110001. There are 68 observed shrink attempts, including 64 gave_up,
three passed and one failed. The final failure records 001 in
`AAMAAAABAAEAAQE=`, with probabilities 1/3, 1/2, 1/2 and no forced choices.
Decoding each envelope independently yields a raw tag, a little-endian
count (6 or 3) and that many Boolean tag/value pairs. Widths 3 and 4
repeated the same observed sequence because the second leaf already
exhausts capacity.

## Distinguishing replay

Pass each blob separately to `h.run(reproduce_blob=...)`. At width 2
both fail on (1, True). Change only width to 1, making a branch fit the
cap. The original tape now selects a unary tuple and reads a false suffix.

| Tape | Trigger | Completed calls | Result |
|---|---|---|---|
| Generated | True | 4 × ((1,), False) | DidNotReproduce |
| Shrunk | True | 1 × (1, True) | ValueError |
| Generated | False | 1 × ((1,), False) | ValueError |
| Shrunk | False | 4 × (1, True) | DidNotReproduce |

All four rows were observed. Keeping the original tape whenever final
draws match would fail both shrunk rows. This is local original evidence
only. No native score or open questions.
