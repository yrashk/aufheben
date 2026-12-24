# rule-invariants — Changing invariant sampling can enable a rejected rule's retry

Safety and reachability · high confidence · Python original at e644ab78.

Run hegeltest 0.6.1 and libhegel 0.53.8 with seed 0, four cases, no
database, generate phase only and print_blob enabled. Log rule entry R,
audit A and probe P with the current count. Start fresh on every callback.

```python
def prop(tc):
    n, seen = 0, set()
    machine = h.Machine(tc).steps(1)
    @machine.rule("change")
    def change(tc):
        nonlocal n
        n += 1
        log("R", n)
        tc.assume(n != 1)
    @machine.invariant("audit", always_run=True)
    def audit(tc):
        log("A", n)
    @machine.invariant("probe", always_run=flag)
    def probe(tc):
        log("P", n)
        if n in seen:
            raise ValueError(n)
        seen.add(n)
    machine.run()
```

Each setting produced six calls with the same sequence A0 P0 R1 A1 P1
A1 P1. The rule rejected and the final check raised ValueError(1).
Decompressing the two hints shows why identical checks can replay differently.

| Probe setting | Blob | Last three choices |
| --- | --- | --- |
| Sampled | `AXicY2cAAi5GEMnIyAhngjkAAp4AJQ==` | false, true, false |
| Always | `AXicY2MAAi5GEMnIyAhnAiEAAjkAIg==` | integer 0, false, false |

Replay sampled with always enabled. After the first P1 the callback runs
R2 A2 P2 A2 P2, raising ValueError(2) at the final check. Replay always
with sampling enabled. All four attempts end just after the first P1,
giving DidNotReproduce. Changing the predicate to fail immediately at P1
reproduces once without the final heading. Disabling the failure under
matching settings also gives DidNotReproduce but all four callbacks
finish the final checks and return from the machine.

The [intermediate check](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/stateful.py#L360-L375)
consults the machine. The [final check](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/stateful.py#L413-L444)
runs unconditionally. F356 checks pool conservation. The retained
`implementations/python/tests/test_stateful.py:78–97` checks report text.
Neither crosses sampled and always-run recordings. Native parity remains open.
