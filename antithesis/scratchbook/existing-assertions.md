# Assertion scan at 7bf04c28 plus the budget campaign

- properties/list_total.py checks a wide prefix, changed window and divisor,
  exact cancellation, forced markers, cut and canonical tape.
- properties/test_list_total.py checks error responses after rejection and
  replays historical reports. No successful reply is required immediately
  after a malformed recording in the same history.
- properties/list_total_budget.py checks generation retries, health, suppressed
  exhaustion and release. It cannot establish replay state isolation.
- properties/list_schedule.py checks reopening a cut. No SDK workload is
  involved. Exact JSON events and public callback reach are observable locally.

At 6f639236 list-total-budget has constant elements. list-precision-filter
checks length and precision with budget 11. Neither proves which copied
choices are suppressed as duplicates across budgets in Pascal.
