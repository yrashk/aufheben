# omitted-bounds — A rejected draw moves the next integer into a different domain

Safety · High confidence · Pinned Python at 1613ebcd

An exact replay must check each choice against the generator that
actually consumes it. Moving the filter threshold makes the same raw
integer a dependent retry or an independent suffix.

## Witness

Use hegeltest 0.6.1 with libhegel 0.53.8, seed zero, one case and
database disabled. Set M = 2¹²⁷, sign s in {−1, 1}, anchor A ≥ 0.
Replay the integer tape (p, s(A+1), s(A+M), 2s) made with
`properties/list_prefix.py:40–47`. For p = A = 0 the positive blob is
`AXicZckhEgAABAXRZaTf3NjRCUbxyoYNhoyLoeSpvd4MMwDE` and the negative
blob is `AXicY2EAAi5GBjj1n4FLgAEDNEAk/wEAKiECvQ==`.

```python
def child(p):
    u = A + p + delta
    src = g.integers(min_value=u) if s > 0 else g.integers(max_value=-u)
    def accept(v):
        attempts.append(v)
        return v >= threshold
    return src.map(lambda x: s*x - A).filter(accept)

value = tc.draw(g.integers(-1, 1).flat_map(child))
suffix = tc.draw(g.integers(-A-M, A+M))
assert suffix == 0
```

Reset attempts per callback and record the child entry and completed draws.
For p = A = 0 the pinned results were as follows.

| delta | threshold | sign | Filter visits | value | suffix |
|---|---|---|---|---|---|
| 0 | 2 | + | 1 | incomplete | unread |
| 0 | 2 | − | 1, M | M | −2 |
| 1 | 2 | either | 1, M | M | 2s |
| 0 or 1 | 1 | either | 1 | 1 | sM |

The second choice under the positive zero bound is capped at M−1.
The negative domain includes −M. A suffix draw admits both endpoints.
A complete failure takes one callback. A divergent replay misses four
times, with no call to the filter for an out-of-domain choice.

## Independent checks

For A in {0, 1, 2²⁰⁰}, p in {−1, 0, 1}, both signs and both edits above,
I checked omitted and explicit endpoints with failing and passing
assertions, 288 runs. The first candidate reaches the filter iff
p + delta ≤ 1. After rejecting it, the second fits iff p + delta ≥ 1
or A = 0 and s is negative. Explicit endpoints used max(M−1, u+M−1)
or min(−M, 1−M−u) for the missing side.

I also checked both signs with p = 0, delta = 1 and threshold 2. Pass
`float(u)` in place of u to expose the effect of Python conversion.
At A = 2⁵³, rounding down loses the second candidate. At A = 2⁵³+1
both candidates fit. At A = 2⁵³+2 rounding up loses the first. The
integer controls always reach the suffix. Changing the assertion to
`suffix == 2*s` gives four complete misses in the fitting cases.
The divergence cases keep four incomplete attempts.

## Evidence

At [d5c3c738](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f),
Python generators/numeric.py lines 30–63 and 91–95 validate integral
floats and derive endpoints. Generators/base.py lines 304–368 bind the
child and retry its filter. Core test_runner.rs lines 233–275 enforce
exact replay. The [assertion scan](../existing-assertions.md) and
test_generators_numeric.py lines 42–73 cover direct bounds and spread.
This probe checks dependent consumption and supplies no native score.

Open questions — None.
