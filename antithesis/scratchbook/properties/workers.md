# Clone schedules and pool access

The [prior audit](../existing-assertions.md) at bce37e65 found no
public history for [worker attribution](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/test_case.py#L470-L526)
or [concurrent pool addition](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/stateful.py#L1015-L1133).
The smallest case uses k=2, seed zero and budget one.

* F455 integrity. Save two clone streams and the parent digit four
  as `AXicZca3DQAACMRAE75h/4GhQkI0PgegmFDGQ75vh2wJ+gBb`.
  Consume early or move the final draw to a clone out of choices.
  Check both incomplete calls and the distinct remaining balances.
* F456 wildcard. Use a longer synthetic second stream. Catch an
  exception on candidate two. Compare the drain after accepting that
  candidate and after exhausting the predicate.
* F457 recovery. Record parent and child digits as
  `AXicY2ZgYGBlBBIMXCCSGYnNBKFYAAPnADo=`. Reverse execution and
  reject a Boolean index on the second clone. Verify its inherited
  worker remains visible. Change the worker without changing the digits.

[Driver](../../../baselines/python_history.py#L1459-L1506),
[time normalization](../../../baselines/python_history.py#L1265-L1272),
[model](../../../properties/public_history.py#L3296-L3409),
[primary](../../../properties/reports/public-workers.json) and
[fresh](../../../properties/reports/public-workers-fresh.json).
Native pool creation, worker assignment and child reporting remain
open. These are serialized schedules only.
