# stateful-boundary — Reject inside a pool filter or after it returns

Safety · High confidence · Python original at 38177546

A consuming filter restores rejected candidates. Once the draw returns,
rejecting the enclosing rule leaves the accepted item consumed. Require
both histories to retry the rule and drain exactly the expected survivors.

## Witness

Use hegeltest 0.6.1 with libhegel 0.53.8. Call `hegel.run` with seed 0,
one test case, `database=""` and only `Phase.generate`. Add 0 and 1 to
a fresh `Pool(tc)`. Register one rule on `Machine(tc).steps(1)` and an
`always_run=True` invariant recording the pool length. On first invocation
draw `pool.values_consumed().filter(predicate)`. Record each candidate
and return False for the first. On the second, either call `tc.reject()`
inside the predicate or return True, record the draw and immediately call
`tc.reject()` in the rule. On retry, drain with plain consuming draws.
Keep the attempt history outside the rule so it survives rejection.

| Rejection point | Candidates | Returned | Invariant lengths | Retry drain |
|---|---|---|---|---|
| Inside predicate | 0, 1 | none | 2, 2, 0, 0 | 1, 0 |
| After draw | 0, 1 | 1 | 2, 1, 0, 0 | 0 |

Both completed in two rule invocations. The intermediate invariant observes
the rejected round, and only the successful drain spends the step.

## Independent checks and control

I checked 64 pairs across seeds 0–15 and (pool size, decision attempt)
in (2,2), (3,2), (3,3), (4,3). Each pair visited identical distinct
candidates up to the decision. Require exactly one drain and two rule
entries. Invariant sizes must be [n, n − returned count, 0, 0]. The
returned item, if any, must be the last candidate. The multiset of returned
and drained items must equal the starting multiset. All 128 runs passed.

Changing only the filtered generator to `values_reusable()` in the late
seed-zero witness visited 0 twice, returned 0 and left two survivors.
Distinctness, size and conservation all detect the mutation.

## Source and scope

At [d5c3c738](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python),
`hegel/stateful.py:268–277,405–444` covers step accounting and invariant
timing. Lines 1029–1081 distinguish a rejected candidate from a completed
draw. Pinned `tests/test_stateful.py:442–523` checks accepted values and
restoration on rejection separately. This pair moves the rejection across
the return point and checks the next rule through public draws. The
[assertion scan](../existing-assertions.md) and CONFORMANCE.md lines 72
and 896 leave native stateful coverage open. Concurrent scheduling and
shrinking remain outside this probe.

Open questions — None.
