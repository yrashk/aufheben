# F515–516 · Scalar and singleton replay

High priority. Hegel d5c3c738 libhegel/src/native/draws.rs 114–138,
162–193, state.rs 1326–1338 and 3201–3237.
[Law](../../../properties/float_shape.py) and
[tests](../../../properties/test_float_shape.py).

Integrity isolated the raw value immediately before a binary32 successor.
Recovery added an unread Boolean. Wildcard review found the maximum
finite projection whose adjacent integer predicates collapse to one double.

* F515 scalar and wrapped closed, open, invalid, widen and retarget vary
  signs, exponents −40 to 50, depth and suffix. Require the exact consumed
  tape. Invalid and open must never complete a draw. Widen completes four
  passing attempts. Retarget reproduces once.
* F516 scalar and wrapped equal and neighbour replay the largest finite
  binary64 choice at both widths. Require exact integer equality and
  misses one unit away. Narrowing the predicate erases that distinction.

[1590101](../../../properties/reports/float-shape.json) and
[1590259](../../../properties/reports/float-shape-fresh.json) cover
supplied tapes only. Worker errors carry no portable exception type.

[Before repairs](../../../properties/reports/float-shape-before/) only
the Python frontend and TypeScript matched every step. Removing Lua's
bound validation triggers accepted-invalid. Converting a tagged threshold
to a double changes the neighbour verdict. The [live controls](../../../properties/check_lua_floats.py)
exercise both mutations. The [C++ API test](../../../implementations/cpp/test_endpoints.h)
checks that opening the domain stops the raw draw before projection.
