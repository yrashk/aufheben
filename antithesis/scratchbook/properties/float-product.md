# F513–514 · Projected tuple windows

High priority. Hegel d5c3c738 libhegel/src/native/draws.rs 162–193,
state.rs 1326–1338 and 3201–3237. Python predicate in
[reference.py](../../../properties/reference.py#L104-L129). The
[law](../../../properties/float_product.py) checks projection bits
independently and requires one failing callback or four passing retries.

* F513 tie, suffix and widen use a midpoint at exponents −20 through
  24. Nested and prefix wrap the same tape one to three times. Zero
  crosses signs. Integer compares 2^k against 2^k+1 for k=53 through 61.
* F514 skip, lower and upper change only the deciding bounds before a
  quiet NaN. Neither pre-scanning all fields nor treating NaNs as equal
  can satisfy these three controls.

Wildcard review isolated the rounding tie at 1. Integrity isolated
the skipped NaN. Recovery exposed Java's false positives at signed zero.
An exception identity check turned all apparent Java matches into errors.
[Tests](../../../properties/test_float_product.py) preserve
[1589101](../../../properties/reports/float-product.json) and
[1589259](../../../properties/reports/float-product-fresh.json) and
the [observations](../../../properties/reports/float-product-observed/).
Generation and shrinking of these products remain open.

F513 recorded and flipped add [generated search histories](../../../properties/float_product_search.py)
at budgets 1–32. Recreate the entire prefix to the first target, check
the float projection independently and require the repaired replay to
miss four times. [Seed 1589601](../../../properties/reports/float-product-search.json)
and [1589797](../../../properties/reports/float-product-search-fresh.json)
cover both widths and all six orders. The search uses generation only.
The [Lua mutants](../../../properties/check_lua_floats.py) collapse a
prefix, round a large integer and continue after NaN. Each changes the
verdict. The [Java control](../../../properties/check_float_product.py)
requires a malformed threshold to give an error between valid replays.
