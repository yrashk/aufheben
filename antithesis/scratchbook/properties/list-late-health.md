# list-late-health — Rejection 50 immediately after valid case ten

Safety · high confidence · fixed-list generation at 20a85a84.

Use three integers in [−127, 127], divisor 6 and budget 11. At seed 82
the first 59 callbacks match the complete budget-10 trace. At callback 60
the first rejected edit takes the cumulative count to 50. The runner must
continue editing the original donor and eventually fill the budget.

| Callback | Values | Sum | Count reached |
| --- | --- | --- | --- |
| 59 | −52, −5, −63 | −120 | valid 10 |
| 60 | −52, −5, −5 | −62 | rejection 50 |
| 61 | −5, −5, −63 | −73 | rejection 51 |
| 62 | −63, −5, −63 | −131 | rejection 52 |
| 63 | −1, 127, 47 | 173 | rejection 53 |
| 64 | −42, 81, 15 | 54 | valid 11 |

Observed via `properties/reference.py` with hegeltest 0.6.1 and libhegel
0.53.8. Suppression leaves the entire trace and pass result unchanged.
Each of 60–62 is unseen and one copy from 59. Callback 61 restores −63,
which is unavailable in 60. Changing only the seed to 7 stops at 59 with
nine passes and rejection 50 on [2, 15, 72] under `filter_too_much`.
Together these distinguish an unconditional limit from disabling the
check too soon.

See the [pinned guard](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L653-L668).
`properties/list_copy_budget.py:21–43` requires a shorter prefix than 50
callbacks, so this interaction needs separate coverage.
