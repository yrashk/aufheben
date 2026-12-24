# F518 · Interior cancellation under the float shape law

Hegel d5c3c738 libhegel/src/native/draws.rs 114–138 and 169–193,
state.rs 1326–1338. Integrity review isolated rounding before addition.
Recovery found a cancellation at two thirds and an equivalent open
ceiling. Wildcard review compared adjacent fractions at one third.

[Law](../../../properties/float_thirds.py) and
[tests](../../../properties/test_float_shape.py). Fix M at the largest
binary32 value. For one, set a floor of −M/2 and replay a positive
overflow at one third of the fraction mask (AAEAAAACVVVVVVVV9Uc=).
For two, set a ceiling of M/2 and replay a negative overflow at two
thirds (AAEAAAACqqqqqqqq+sc=). Vary exponents, wrappers, order and
unread tails. Require the signed raw choice in the consumed prefix.

* left, zero and right move by one raw word. In units of 2⁷⁴ expect
  (−6,0,5) and (−6,0,4). A threshold of 4.5 units separates the right steps.
* exact and next straddle the projected right value by one integer.
* alias opens the next endpoint outwards. miss raises its threshold by
  one. inward and outward cross zero by changing the effective bound.

[1592101](../../../properties/reports/float-thirds.json) and
[1592259](../../../properties/reports/float-thirds-fresh.json) record
the original paths. [Lua mutations](../../../properties/check_lua_floats.py)
change the denominator and ignore an open floor. Check the callback
bits and effective constraints separately. Generation remains untested.
