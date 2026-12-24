# Phase and health complements

The [model](../../../properties/public_history.py#L3931-L4000) selects
first occurrences from an ordinary generation prefix. The
[driver](../../../baselines/python_history.py#L2021-L2060) receives
only predicates and settings, never an expected draw sequence.
Use k=2, seed zero and budget one.

* F482 recovery. Re-enable only filter_too_much from
  [the full suppression set](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/settings.py#L51-L106).
  Require 128, then 1925 on the same wrapper. Check both orders. Keep
  the shorter native diagnostic as a discrepancy.
* F483 integrity. Fail explicitly at -2, outside the generated range.
  Compare a [health cause](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L526-L569)
  with a failure group. Remove either phase and then both.
* F484 wildcard. Exchange AAEAAAAACgIAAACAAA== and AAEAAAAACgIAAACFBw==
  from actual failures. Check [replay precedence](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L644-L669)
  with a changed predicate and an empty phase set.

[Primary](../../../properties/reports/public-gates.json) and
[fresh](../../../properties/reports/public-gates-fresh.json) runs
exclude timing-dependent failures and persistent example databases.
