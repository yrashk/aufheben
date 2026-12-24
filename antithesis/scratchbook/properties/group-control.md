# group-control — One user exception preserves the entire control group

Safety and reachability · high confidence · Python original at 5ba713ce.

Use hegeltest 0.6.1 with libhegel 0.53.8, seed 0, five cases, database
disabled, generate and shrink phases, observation and print_blob enabled.

```python
def prop(tc):
    x = tc.draw(g.integers(0, 3))
    members = [h.AssumeFailed(), h.InvalidArgument("bad")]
    if x:
        members.append(ValueError(x))
    if wrap and x == 1:
        members[-1] = ExceptionGroup("wrap", [members[-1]])
    raise BaseExceptionGroup("outer", [
        h.StopTest(), BaseExceptionGroup("inner", members)
    ])
```

Three runs of each form produced the same results. Both started with
0 followed by six 3s. With wrap disabled the suffix was 0, 1, 2, 1.
Enabling wrap changed the suffix to 0, 1, 2, 1, 1, 2. Both reported
gave_up, failed, failed and saved `AAEAAAAACgEAAAAB`. The final exception
contained ValueError(1) in its respective nesting even when the last
callback drew 2. Comparing only the leaves and blob misses the difference.

Replay the recorded one with wrap disabled. Keep the outer StopTest.

| Inner members, in order | Result |
| --- | --- |
| AssumeFailed, InvalidArgument, ValueError | One callback, entire nested group |
| ValueError, InvalidArgument, AssumeFailed | One callback, entire group in the new order |
| AssumeFailed, InvalidArgument | Four callbacks, DidNotReproduce |
| InvalidArgument, AssumeFailed | One callback, InvalidArgument("bad") |

The [runner](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L253-L280)
selects the first non-StopTest leaf only for pure control groups. Its
[origin](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L173-L189)
includes nested structure. The retained `implementations/python/tests/test_runner.py:787–828`
tests control selection and a flat mixed group separately. This witness
links both to one recording and a changed shrink schedule. Native parity
remains open.
