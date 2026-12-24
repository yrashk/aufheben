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
