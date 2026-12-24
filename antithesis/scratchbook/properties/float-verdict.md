# F511–512 · Scalar float verdicts

High priority. Hegel d5c3c738 libhegel/src/native/draws.rs 124–138
and 169–193, state.rs 1326–1338 and 3201–3237. [Executable law](../../../properties/float_verdict.py)
and [tests](../../../properties/test_float_verdict.py).

Integrity review isolated the asymmetric cancellation. Recovery and
wildcard reviews independently reproduced forced failure on signed zero.
Extend the controls with unordered values. A tuple containing a float
uses a different comparison path and remains open.

* F511 floor, exclude and widen replay a positive power at exponents
  128–1023. Require the negative floor only at width 32. Cancel and
  endpoint use the opposite sign and all mantissa bits. Ceilings
  2⁻¹²⁶ to 2⁷² disappear in binary64 addition to MAX32.
* F512 zero, strict and unordered require one callback on failure and
  four on passing replay, including payload bits. A negated pair of
  strict outside comparisons would misclassify NaNs. The verdict
  mutations exercise each subset independently.

[Seed 1588101](../../../properties/reports/float-verdict.json) and
[1588259](../../../properties/reports/float-verdict-fresh.json) preserve
wire errors separately from wrong outcomes. These are supplied tapes,
not generation or shrink evidence.

F512 winner and successor extend the predicate check to
[real shrink outputs](../../../properties/float_winner.py) from the pinned
search. Vary both widths, bounds, inner seeds and budgets. Require the
existing predicate to reproduce and the next binary64 threshold to miss
four times, even for width 32. [First](../../../properties/reports/float-winner.json)
and [fresh](../../../properties/reports/float-winner-fresh.json) runs
record misses without adding them to replay denominators.

A targeted threshold mutation rounds the changed predicate back to
binary32. In all 78 narrow histories (43 plus 35), this collapses the
successor onto the old callback and would repeat the original failure.
The test compares the mutated event against the required passing event.
