# rule-retries — The last success and retry exhaustion share a recording

**Safety and reachability, high confidence.** The [assertion scan](../existing-assertions.md)
at e644ab78 identifies a one-rule pool check. The retained Python
`tests/test_stateful.py:442–507` covers pool filtering and restoration.
Here two rules compete for one step. The same hint and final draw can
hide whether any rule succeeded.

## Witness

I ran hegeltest 0.6.1 with libhegel 0.53.8, seed 0, budget one, generate
only and database disabled. Enable `HEGEL_EXPERIMENTAL_OBSERVABILITY_CHOICES=1`
and observe generation and final failure. For every callback start fresh
lists for attempts, accepted rules, invariant visits and suffixes.

```python
m = h.Machine(tc).steps(1)
def step(child, name):
    attempts.append(name)
    if len(attempts) < n:
        child.reject()
    accepted.append(name)
m.rule("A", lambda child: step(child, "A"), weight=1)
m.rule("B", lambda child: step(child, "B"), weight=1)
m.invariant("count", lambda child: visits.append(len(attempts)), always_run=True)
m.run()
suffixes.append(tc.draw(g.integers(0, 9)))
if suffixes[-1] == trigger:
    raise ValueError(trigger)
```

Set trigger equal to the observed suffix. Each row fails six times.

| n | A attempts | B attempts | Accepted | Discarded spans | Choices | Suffix |
|---|---|---|---|---|---|---|
| 999 | 659 | 340 | B | 998 | 4906 | 8 |
| 1000 | 659 | 341 | B | 999 | 4910 | 5 |
| 1001 | 659 | 341 | none | 1000 | 4910 | 5 |

Visits run from zero through the number of attempts with the last count
repeated. The final two rows have byte-identical blobs. Count discarded
spans and log acceptance independently. Python `hegel/stateful.py:409–445`
notifies the machine after rejection, closes the round span with a discard
flag and runs the intermediate and final invariant checks.

## Replay controls

Supply the actual failure recording from n = 1000. At n = 1001 trigger 5
fails once. Trigger 8 gives four completed calls with suffix 5 followed by
DidNotReproduce. At n = 999 both triggers give four interrupted calls with
no suffix after the second visit at 999. Reversing the edit and replaying
the n = 999 tape at n = 1001 stops after 999 rejected attempts but still
reaches suffix 8. Trigger 8 fails once and trigger 5 misses four times.
These observations separate exhaustion from an interruption during the
following draw. They apply to the tested one-step scheduler only.
No native score or open questions.
