# F517 · Signed overflow under the float shape law

High priority. Hegel d5c3c738 libhegel/src/native/draws.rs 169–193,
state.rs 1326–1338. Aufheben properties/reference.py 103–110, 126–129.
Integrity review isolated the omitted upper bound. Recovery paired it
with an unread Boolean. Wildcard review isolated the sign reversal.

[Signed overflow](../../../properties/float_overflow.py) uses the
[shape comparison](../../../properties/float_shape.py). Select a sign
(negative or positive), width (32 or 64) and threshold (below, equal
or above), for example negative32-equal. Exponents span 128 to 1023.
Generate zero or all-one fractions, sign order, zero to three wrappers
and optional unread suffixes. For either sign, binary32 projects to
the low or high endpoint respectively. Binary64 preserves the sign.
Reproduce once at or below the callback integer and miss four times
above it. Require the original signed word in the consumed prefix.

The single-choice tape AAEAAAAC////////7/8= kills sign saturation at
negative32-equal and threshold rounding at negative64-above.
[Regressions](../../../properties/test_float_shape.py) also cover the
opposite endpoint at magnitude 2¹²⁸. [Lua controls](../../../properties/check_lua_floats.py)
distinguish callback and verdict errors. [1591101](../../../properties/reports/float-overflow.json)
and [1591259](../../../properties/reports/float-overflow-fresh.json)
leave six paths with replay errors. Interior fractions and native
search for these tapes remain outside this check.
