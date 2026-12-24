# giant-search — One unit of score can change which integer fails

**Safety and reachability, high confidence.** At 1613ebcd the
[assertion scan](../existing-assertions.md) covers half-bounded integer
spread and minima. The [target law](target-search.md) covers invalid
scores and search order. The [float law](float-boundary.md) varies draw
precision. Here the draw stays integral and only an additive score
constant changes. Python converts the score at `hegel/test_case.py:354–377`.

## Witness

I ran hegeltest 0.6.1 with libhegel 0.53.8, seed 0, database disabled,
budget 12 and phases generate and target. Observe both phases. Use
`A = 2**200`, `M = 18598378766165` and `C = 2**98 + 2**45 - M`.

```python
def prop(tc):
    y = tc.draw(g.integers(A)) - A
    calls.append(y)
    tc.target(shift + y, "x")
    tc.assume(y != ban)
    if y == 1:
        raise ValueError(y)
```

The first ten offsets for finite shifts below were 0, 759977847, 8429,
1632182, 3305514, M, 5534, 221797787279, 1468069 and 161154.
At 2⁹⁸ adjacent binary64 values are 2⁴⁶ apart. C + M lies exactly halfway
and rounds down to the even significand. All ten scores tie. Adding one
makes M the unique winner without changing the integer ranking.

| Shift | Ban | Additional generation | Target offsets | Outcome |
|---|---|---|---|---|
| C | none | — | 0, 1 | ValueError |
| C + 1 | none | — | M, M+1 | return |
| 2⁹⁷ | none | — | M, M+1 | return |
| 2⁹⁸ | none | — | 0, 1 | ValueError |
| 2⁹⁸ | 0 | 62024 before search | 759977847, 759977848 | return |
| 2⁹⁸ | 1 | 1961 after search | 0, 1 rejected | return |

The ban on zero identifies the first valid winner among ties despite
later smaller and larger offsets. Each ValueError row calls the property
six times at offset 1 including the first failure. The final recording
`AXicY2QAAi4pIMHIgAMwAgAEpQAo` replays under shift 2⁹⁷ with one call at
1. Banning 1 on replay produces four attempts then DidNotReproduce.

## Controls

At shifts 2⁹⁷ and 2⁹⁸ I repeated all three ban settings with explicit
upper bound A + 2¹²⁷ − 1 per `hegel/generators/numeric.py:38–62`.
Callbacks, phases, statuses and reproduction blobs matched. Generation
alone at 2⁹⁸ with no ban visits 62024 and 689116 instead of the two
target offsets. A shift of 2¹⁰²⁴ raises OverflowError with six calls at
zero even with targeting disabled. This separates conversion at the API
call from [search](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/targeting.rs#L159-L202).
No native scores or open questions.
