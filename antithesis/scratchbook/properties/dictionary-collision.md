# dictionary-collision — A key edit keeps both entries but moves the next draw

**Safety and reachability, high confidence.** A duplicate projected key
consumes a key choice and skips the value. Replacing that key by an
accepted one can change the following draw even when both ordered entries
and both value callbacks remain identical. At d347243f the
[assertion scan](../existing-assertions.md), `properties/differential.py:883–921`
and `implementations/python/tests/test_generators_collections.py:191–210`
cover capacity, distinct values and accepted entries separately.
In pinned Python `hegel/generators/collections.py:411–435` the duplicate
branch rejects and continues before drawing the value.

## Witness

I ran hegeltest 0.6.1 with libhegel 0.53.8, seed 0, budget one, generate
only and database disabled. Log every entry into the property and each
mapped key and value separately. K logs its raw argument and returns
`x % 2`. V logs its argument and returns it unchanged.

```python
gen = g.integers(0, 2)
items = tc.draw(g.dicts(gen.map(K), gen.map(V), min_size=2, max_size=2))
suffix = tc.draw(gen)
completed.append((list(items.items()), suffix))
if suffix == trigger:
    raise ValueError(suffix)
```

With trigger 2, all six calls consumed 200112 (one digit per choice).
Generation and final observations both contained the dictionary span
[0,5) and suffix [5,6). The generated blob was
`AXicY2MAAi5GIMEEoRhQKEYUigkAB6wATw==`.

## Replay controls

I encoded each tuple with `properties/list_prefix.py:canonical` and supplied
it through `h.run(reproduce_blob=...)`. Every completed call returned
ordered items [(0, 0), (1, 1)]. A hit means one call raising ValueError.
A miss means four attempts then DidNotReproduce. S labels the suffix.

| Tape | Per-attempt log | Trigger 2 | Trigger 1 |
|---|---|---|---|
| 200112 | K2 V0 K0 K1 V1 S2 | hit | miss |
| 201112 | K2 V0 K1 V1 S1 | miss | hit |
| 20011 | K2 V0 K0 K1 V1 | miss | miss |
| 20111 | K2 V0 K1 V1 S1 | miss | hit |
| 20112 | K2 V0 K1 V1 S2 | hit | miss |

Editing choice three accepts the new key immediately. Cutting the last
choice then leaves the edited replay intact while the original exhausts
after V1, before reaching the assertion. Deleting the duplicate directly
restores S2. Testing final dictionaries alone would miss a spurious value
draw or an incorrect suffix position. This probe adds no native score.
No open questions.
