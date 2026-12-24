# list-budget-wildcard — A duplicate copy can change the next fresh pair

Safety · high confidence · F351 fixed-list generation at 6f639236.

Generate two integers in [x, x+1] with x = 2⁶², seed 1, divisor 2. Write
each pair as offsets from x. Only 00 and 11 pass. Copying either element
of a passing pair onto the other reproduces the current tape. A proposal
must consume randomness without adding a duplicate callback. A later fresh
draw may still repeat a tape.

| Valid budget | Callbacks | Required relationship |
| --- | --- | --- |
| 1 | 3 | 01 10 00, matching callbacks 2–4 of the longer runs |
| 10 | 23 | Starts with 00 and ends with 11 |
| 11 | 25 | Preserve all 23 events and append 10 11 |
| 12 | 30 | Preserve all 25 events and append 01 01 10 01 11 |

Observed via `properties/reference.py` using `record(p, 1, budget=b)` with
hegeltest 0.6.1 and libhegel 0.53.8. Change only the divisor at budget 12
to 2x+3. This forces 50 rejections. Its first 23 choice sequences agree
with the accepting run, then callback 24 is 11 instead of 10. Skipping
the duplicate proposals entirely would miss this divergence. Compare the
nodes through callback 23 independently of verdict and validate every sum.

The native Python model at `implementations/python/hegel/engine.py:387–406`
and `:445–475` explains the stream shift. The pinned traces establish the
observable difference. `properties/list_schedule.py:65–83` compares only the
first ten callbacks across predicates. `properties/list_total_budget.py:13–22`
uses constant elements that hide the shift. Pascal at `implementations/pascal/worker.pas:595–621`
had no list generation entry point at this revision.
