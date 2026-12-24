# F519 · Repeated float draws in a shared stream

Hegel d5c3c738 test_runner.rs 713–720, 3613–3708 and native/draws.rs
169–193. Integrity and recovery review distinguished mixed width streams
from replay. Wildcard review identified identical callbacks with different
stream consumption. Exercise both effects with repeated generator spans.

[Law](../../../properties/float_copy.py) and
[tests](../../../properties/test_float_copy.py). With seed zero, draw two
binary32 floats from 1 through 1+2⁻²³ then a Boolean. At callback ten the
distinct choices x and y both round to 1. Expect y,y then x,x. The suffix
stays false. Widen one generator and its minimum nonzero magnitude changes.
The spans no longer have interchangeable constraints.

* copy, split, fresh vary equal and mixed widths, exponents, nesting,
  seed and budget. Seed zero with no wrappers first separates C++ and
  adapted Python at budget 11 and standalone Python at 12. Lua separates
  at 11 with widths 32 and 64. At budget 10 all five match.
* first and second each have hidden, visible and changed subsets. Replay
  AAMAAAACjToEAQAA8D8CjToEAQAA8D8BAA== and
  AAMAAAAC2hwtCgAA8D8C2hwtCgAA8D8BAA==. Widen both and switch the
  exact predicate. Only one tape fails at each widened threshold.

[1593101](../../../properties/reports/float-copy.json) and
[1593259](../../../properties/reports/float-copy-fresh.json) score the
subsets independently. Replacing the second copy with the first changes
a choice node without changing the callback. Shrinking remains separate.
