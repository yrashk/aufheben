# causal-origin — A hidden context can separate identical exceptions

Safety · High confidence · Original Python at 5ba713ce

During search, group by the explicit cause when present, otherwise the
context, even if display is suppressed. During stacked replay, preserve
one failure per reproducing tape even when the new origins coincide.

## Witness

I ran hegeltest 0.6.1 with libhegel 0.53.8, seed 0, one test case,
database disabled, generate and shrink enabled, stop_on_first_failure
False and report_multiple_failures True. Capture reproducer hints and
observe all phases. Keep the two KeyError raises on distinct lines.

```python
x = tc.draw(g.integers(0, 1), name="x")
calls.append(x)
if x == repair:
    return
try:
    if x == 0:
        raise KeyError("same")
    raise KeyError("same")
except KeyError as original:
    cause = dict(hidden=None, direct=original, mask=KeyError(x))[mode]
    raise ValueError("wrapped") from cause
```

With repair None, hidden and direct both visited 1 six times then
0, 0, 0, 1. The observed values were generate 1, shrink 0, final 1,
final 0. Both returned two ValueError("wrapped") failures. Under hidden
both had a suppressed KeyError context and no cause. Check equality
partitions of metadata.interesting_origin across visits, excluding
literal paths and line numbers. The two sites produced distinct origins
in both modes. The captured tapes in order were `AAEAAAAACgEAAAAB`
and `AAEAAAAACgEAAAAA`.

Mask supplied an unraised KeyError with differing arguments but a common
unknown location. The two contexts still exist. The generated and shrink
origins now agree, the calls are 1 six times then 0, 0, and only the
zero failure and hint survive.

## Changed predicate and controls

Replay both hidden hints under mask. The causes retain arguments 1, 0
in order. Setting repair to 1 gives callbacks 1, 1, 1, 1, 0 and only
the zero cause. Neither replay emits case observations or new hints.
I checked 72 mask replays across adjacent domains beginning at −2, −1,
0 and 1, seeds 0 and 3, hint orders [0,1], [1,0] and [0,0,1], and
three predicates repairing neither endpoint or exactly one. Each repaired
occurrence spent four calls. Each remaining occurrence produced one
failure, including duplicates.

## Evidence

Pinned [runner.py](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py)
lines 173–189 traverse the chain and lines 372–408 replay separately.
Python test_runner.py lines 739–784 cover origin strings and distinct
cause types. The [assertion scan](../existing-assertions.md) and
properties/public_history.py origins check leave same-type context
precedence across search and replay open. No native score is implied.

Open questions — None.
