# repeated-steps — A rejected repetition can be essential to a later failure

Safety and reachability · high confidence · original Python at c0b96e64.

Use seed 0, four cases, no database, generate and shrink phases,
`print_blob=True` and a reproducer that captures the blob. Start each
callback with a fresh flag and collect both attempted and admitted steps.

```python
def prop(tc):
    armed = False
    def step():
        nonlocal armed
        x = tc.draw(g.integers(0, 3))
        if x == 0:
            armed = True
        tc.assume(x != 0)
        if armed and x >= 2:
            raise ValueError(x)
    tc.repeat(step)
    raise AssertionError("repeat returned")
```

On hegeltest 0.6.1 and libhegel 0.53.8, the first case passed without
steps. The next failed on [0, 0, 2]. Shrinking removed one zero and kept
the other. Three runs each made 891 callbacks. The final report retained
both repetition headings for [0, 2]. Only 2 passed the assumption.
Generation alone kept [0, 0, 2] and produced a different recording.

Replay `AXicY2MAAi5GEMnIiMZgYmQAAANLAC8=` from the shrunk run.

| Change | Attempts per callback | Result |
| --- | --- | --- |
| Original | 0, 2 | One callback, ValueError(2) |
| Admit zero too | 0, 2 | One callback, ValueError(2) |
| Move arming below the assumption | 0, 2 | Four callbacks, DidNotReproduce |
| Raise the threshold to 3 | 0, 2 | Four callbacks, DidNotReproduce |

The admitted-zero control also shrank to identical bytes. Check the
admitted steps independently so a missing assumption cannot silently pass.
The [loop](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/test_case.py#L442-L460)
restores the draw handle while closure mutations persist. The retained
`implementations/python/tests/test_test_case.py:235–279` checks shrinking
and rejection separately. This witness requires both in the same recording.
Native parity remains open.
