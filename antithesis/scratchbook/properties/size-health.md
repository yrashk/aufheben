# size-health — An overrun and a rejection spend different health budgets

**Safety and reachability, high confidence.** Both observations say
`gave_up`. The pinned Python original exposes distinct metadata and
separate health thresholds. At c0b96e64 the [assertion scan](../existing-assertions.md)
has no size suppression history. `implementations/python/tests/test_runner.py:426–434`
checks recursive span nesting for the initial health error alone.

## Witness

I ran hegeltest 0.6.1 with libhegel 0.53.8 on Python 3.12. Use seed 0,
database disabled, two cases, generate only and suppress `too_slow` in every
run. Observe callbacks and `hegel.observability.observe` case metadata.

```python
def nest(tc):
    tc.start_span(1)
    nest(tc)

def prop(tc):
    bit = tc.draw(g.booleans())
    calls.append(bit)
    if bit:
        tc.reject()
    nest(tc)
```

Each row adds the indicated suppression to the previous row. A false bit
reaches the Python stack guard and a true bit explicitly rejects.

| Added suppression | Calls | False | True | Outcome |
|---|---|---|---|---|
| none | 1 | 1 | 0 | large_initial_test_case |
| large_initial_test_case | 29 | 20 | 9 | test_cases_too_large |
| test_cases_too_large | 127 | 77 | 50 | filter_too_much |
| filter_too_much | 459 | 229 | 230 | Unsatisfiable |

In the second row the 29 observations split into 20 with `data_status=0`
and nine with `data_status=1`. Counting all abandoned cases as invalid
would lose the size check and stop the third row prematurely.

## Distinguishing controls

* Suppress only `test_cases_too_large` alongside `too_slow`. The first
  callback still trips the initial check. Set `unbounded_choices=True`
  on row two and it still stops at 29. Python stack protection survives
  removal of the engine choice limit.
* Change budget to one in row one. The simplest-case probe disappears.
  The first four draws are false, false, true, true and the 20th overrun
  trips the size check on call 29.
* Replace recursion with 1,000 calls to `tc.start_span(1)` in a loop,
  followed by 1,000 calls to `tc.stop_span()`. Row one returns after two
  valid cases. At 1,001 balanced spans the 35 false cases reach the end of
  the body and 15 true cases reject. All 50 are invalid and the filter
  check fires. With the initial check suppressed I observed 50
  `gave_up` cases with `data_status=1`.

The Python stack guard in `hegel/test_case.py:545–586` raises StopTest.
The core [span guard](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L2622-L2638)
marks the case invalid at lines 2676–2682. The [initial check](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L573-L596)
precedes the checks at lines 653–678. I repeated the mixed history with
Python recursion limits 500 and 1,000. Exact stack depth is outside the
assertion. These are local Python observations only. No open questions.
