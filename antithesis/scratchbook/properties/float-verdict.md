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
