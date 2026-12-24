# Decorated machine dispatch

High priority. At 5fa879b7 [the scan](../existing-assertions.md) found
direct machine checks but no class dispatch histories. The pinned Python
[role scans and binding](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/stateful.py#L796-L834)
are independent. [Sequential execution](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/stateful.py#L405-L443)
checks invariants at the start, between steps and at the end.
[Overrides](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/stateful.py#L837-L887)
act on a built machine in keyword order.

* F425 wildcard. Parent tick is a rule, child tick an always-run
  invariant. Seed zero, budget two, one step. Fail at visit four.
  Replay through state_machine_test at visits one through five and
  compare the role named in the exception notes.
* F426 integrity. Remove the child decorator. Only the inherited rule
  remains, bound to the child. Redeclare the rule and change the
  name while retaining the call trace.
* F427 recovery. Seed zero, budget one, two steps. Apply steps=1 and
  then an unknown option. The built machine retains the shorter limit.
  Reverse the options, rebuild or replay the shorter recording on the
  longer plan. Change the suffix predicate from eight to zero.

[Driver](../../../baselines/python_history.py#L1038-L1109) and
[model](../../../properties/public_history.py#L2378-L2460) verify
construction, ordered calls, role trailers, choice constraints, forced
flags, spans, recording payload and retry count. See the
[primary](../../../properties/reports/public-dispatch.json) and
[fresh](../../../properties/reports/public-dispatch-fresh.json) reports.
Both validation controls match. Native registration remains blocked
before the first step. No concurrent scheduling claim.
