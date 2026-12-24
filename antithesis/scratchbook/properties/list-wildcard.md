# list-wildcard — Raising the minimum unmasks a cancelling suffix

Safety · high confidence · candidate subset of `list-total` at 7bf04c28.

Keep the entire tape, maximum and predicate fixed. Change only the minimum
to cover a recorded false marker inside the tape. It must switch from an
ordinary stop to a forced continuation. This changes which sum reaches the
filter even though the source bytes are identical.

For seed zero take x = 2⁶², bounds [−x, x], maximum four, divisor 2¹⁰⁸⁷ + 1
and failure window [0, 0]. In `variable_markers.records([x,x,-x,-x])`
replace record 4 (zero based) with FALSE. Use this raw envelope twice.

```
AAkAAAABAQAKCAAAAAAAAAAAAABAAQEACggAAAAAAAAAAAAAQAEAAAoIAAAAAAAAAAAAAMABAQAKCAAAAAAAAAAAAADAAQA=
```

| Minimum | Delivered sum | Verdict | Original Python assertion reach |
| --- | --- | --- | --- |
| 1 | 2⁶³ | reject | false on all four attempts |
| 3 | 0 | fail | true on the first attempt |

Observed with `python -I baselines/python_replay.py` and
`observe_rejection=true` on hegeltest 0.6.1 and libhegel 0.53.8.
Check all five versus nine nodes and canonical blobs independently.
Reading the false marker before enforcing the minimum loses the second
failure. Including the unused suffix in the first sum loses rejection.

At `properties/variable_markers.py:66–97` resume rewrites the suffix.
At `properties/list_total.py:35–72` cut changes the maximum and both
marked steps pass the filter. Neither pair isolates this minimum change.
Use `properties/variable_markers.py:32–63` for the tape and expected nodes,
overriding the prefix verdict to reject, and `baselines/python_replay.py:106–125`
to distinguish rejection from a passing assertion. At discovery, worker coverage was
unmeasured for this pair.

The subsequent [worker campaign](../../../properties/reports/list-order-edge.json)
matched both steps on twelve paths. The [public replay](../../../properties/reports/list-order-public-edge.json)
matched both callback histories. No open questions.
