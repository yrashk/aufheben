# graph-branches — A shared span lets two failure paths recombine

**Safety and reachability, high confidence.** At 8df6cf15 the
[assertion scan](../existing-assertions.md) and F376 cover singleton
graph retry and interruption. They do not distinguish a graph from a
set of whole recorded paths or an unrestricted lookup by label.

## Witness

I used hegeltest 0.6.1 and libhegel 0.53.8, seed 0, generate only,
one case, no database and quiet nondeterminism handling. Append an empty
row to the log on callback entry. Alternate routes 1245 and 1346 starting
with 1245. Each digit i denotes a separate top-level span.

```python
for i in route:
    tc.start_span(i)
    row.append(tc.draw(g.integers(i, i)))
    tc.stop_span()
if len(log) == 1:
    raise KeyError()
raise ValueError()
```

The original produced 32 calls with exactly those two paths. Preserve both
the generation observation's flat recording and the final observation's
graph. For each replay set a fixed route and widen every integer generator
to [0,9] so the generator cannot supply the expected value from its bounds.
Raise ValueError only after the whole route, or return there for repair.

| Recording | Requested spans | Logged values per attempt | Outcome |
|---|---|---|---|
| Graph | 1246 | 1246 | ValueError once |
| Graph | 1345 | 1345 | ValueError once |
| Graph | 1246, repaired | 1246 | DidNotReproduce after 29 completed calls |
| Graph | 1247 | 124 | DidNotReproduce after 29 interrupted calls |
| Graph | 126 | 12 | DidNotReproduce after 29 interrupted calls |
| Graph | 124 | 124 | ValueError once |
| Flat | 1246 | 1245 | ValueError once |

Neither recombined path occurred during discovery. The flat recording
`AXicY2EAAi5GIMEIoZggFAuEYgUAA8sAPQ==` ignores the changed label.
Removing span 4 during discovery yields a second graph from 125 and
136. Both replay in one call. Asking for 126 or 135 then stops after
12 or 13 on all 29 attempts even though both final labels are present.
This control requires the shared state before combining branches.

The [graph definition](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/graph.rs#L1-L26)
explains state identity and edge ties. The [runner](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L277-L313)
stops exact graph replay at the first observed failure. The two recombined
paths and unknown final label gave identical results on three fresh
recordings, including the repaired runs. Local original observations only.
No open questions.
