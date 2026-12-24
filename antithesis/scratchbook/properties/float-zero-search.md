# F520 · Signed ceilings in scalar float shrinking

Hegel d5c3c738 native/core/choices.rs 684–729, native/shrinker/floats.rs
79–98 and 234–331. Wildcard review found that the same final blob does
not imply the same sequence of attempts. Integrity and recovery review
also identified NaN canonicalization and infinity sign changes. These
require different predicates and remain outside this finite law.

[Program](../../../properties/float_zero_search.py) and
[regressions](../../../properties/test_float_shrink.py). At seed 0,
budget 2, fail on negative draws from −0.75 to zero. The positive
ceiling probes +0, −0.5, −0, −0.75 and −0.625. The negative ceiling
starts at −0 and skips the later −0. Only −0.5 improves. Both tapes
are AAEAAAACAAAAAAAA4L8=. Removing the second sign in the
[Lua mutation](../../../properties/check_lua_floats.py) changes the
first differing raw node.

* positive and negative vary the width, power of two, lower bound and
  budget. One or two more negative neighbors fail without improvement.
* retain and exclude replay the same tape after changing the window.
  The fresh search varies the seed without imposing the control order.

[1594101](../../../properties/reports/float-zero-search.json) and
[1594259](../../../properties/reports/float-zero-search-fresh.json)
score all seven subsets independently.
