# F509–510 · Binary32 midpoint histories

High priority. Hegel d5c3c738 libhegel/src/native/shrinker/floats.rs
82–111 and 240–329, core/choices.rs 685–728 and 815–897, draws.rs 86–196.
[Law](../../../properties/float_midpoint.py) and
[regressions](../../../properties/test_float_midpoint.py).

Integrity review identified parity changes in raw midpoint probes.
Wildcard review reduced adjacent searches to seed 0 and three draws.
Replaying the saved midpoint independently at width 64 established
the recovery control. Keep F508 because it tests a different decision.

* F509 even, odd and search require exact traces. For seed zero the
  first integer in the upper rounding interval is its midpoint plus
  the upper significand parity. Require an accepted shrink and final
  endpoint at exponents 24–35. Search varies seed and may miss.
* F510 even-widen and odd-widen expose the raw choice. At exponent 24
  the odd control retains 16777218. The even tape carries 16777219.
  Both restore subsets require failure at the saved integer. Tests
  reject storing the callback and forcing all replays to fail.

[Seed 1587101](../../../properties/reports/float-midpoint.json) and
[1587259](../../../properties/reports/float-midpoint-fresh.json) cover
positive adjacent endpoints only. Negative intervals remain open.
