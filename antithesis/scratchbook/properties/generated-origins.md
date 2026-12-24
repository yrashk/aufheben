# generated-origins — Shrinking discovers a second failure

**Safety and reachability, high confidence.** The original Python runner
can start with the smallest failing choice and discover a larger bug while
shrinking. Reporting both origins changes the final replay order and count.
The [assertion scan](../existing-assertions.md) leaves this interaction open.
`CONFORMANCE.md:5037–5047` covers supplied recordings.
`implementations/python/tests/test_runner.py:455–466` checks two exception
types and output over a budget of 300. Neither requires the second origin
to first appear in shrink.

## Reproducer

Use hegeltest 0.6.1 with libhegel 0.53.8. Set `database=None`,
`test_cases=1`, `stop_on_first_failure=False` and quiet verbosity.
Observe generate and shrink with `hegel.observability.observe`.

```python
def prop(tc):
    x = tc.draw(g.integers(0, 1))
    calls.append(x)
    if x == 0:
        raise ValueError(x)
    raise IndexError(x)
```

Each digit in the measured sequences below is one callback. G and S are
the generated and shrunk observations. Finals have phase None. 1 maps to
IndexError and blob `AAEAAAAACgEAAAAB`, 0 to ValueError and
`AAEAAAAACgEAAAAA`. Final order agrees with exception member order.

| Seed | Shrink enabled | Report multiple | Calls | G | S | Finals |
|---|---|---|---|---|---|---|
| 0 | no | either | 111111 | 1 | — | 1 |
| 0 | yes | no | 1111110010 | 1 | 0 | 0 |
| 0 | yes | yes | 1111110010 | 1 | 0 | 10 |
| 3 | no | either | 000000 | 0 | — | 0 |
| 3 | yes | no | 000000110 | 0 | 1 | 0 |
| 3 | yes | yes | 0000001110 | 0 | 1 | 10 |

Observe all three streams separately. Seed 0 has identical callback
values across reporting settings but different observations. Seed 3
would catch sorting by discovery order or discarding larger origins.
Collapsing both raises into a single `raise ValueError(x)` at one site
produced only ValueError(0) with shrinking and multiple reporting on both
seeds. This control would expose grouping by exception message.

## Evidence

Pinned [runner](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L835-L867)
rechecks live origins during shrinking. Lines 984–993 count failure against
budget when stop-on-first is off. Lines 1079–1086 sort by descending choice
key and retain the smallest in single mode. Lines 1386–1402 use a time guard
in the stop-on-first multiple reporting path, outside this experiment.
Python `hegel/runner.py:173–189,441–472` identifies origins and retrieves
the corresponding exception. These are local original observations only.
No native score or open questions.
