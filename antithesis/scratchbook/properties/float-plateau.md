# Rounding before clamping

[Executable model](../../../properties/float_plateau.py) and
[mutations](../../../properties/test_float_plateau.py). At seed
1583101 replay the first scalar AAEAAAAC/////////8c= and then
AAEAAAAC/v///////8c= at width 32. Both use ceiling −2⁷⁴.

* F501 integrity and recovery. The [clipped interval](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws.rs#L178-L193)
  starts at negative binary32 max. Binary64 spacing there is U = 2⁷⁵.
  For a ceiling −c the range loses round-to-even(c/U) steps. Pair
  consecutive even and odd indices in below, tie and above. Half
  isolates the first even tie. Finite adds a lower bound invalidating
  one raw choice and requires an exact retry.
* F502 wildcard. The [product](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1326-L1338)
  rounds separately. For offsets k from 1 through 32 the fraction rounds
  to 1 − k/2⁵². The range in units of U is 2⁵³ − 2²⁹ minus at most 32,
  so rounding the product removes exactly 2k additional steps. Check
  product, shift_below, shift_tie and shift_above. Invert the threshold
  and inject a fused result. This integer model is local to those bounds.

[Primary](../../../properties/reports/float-plateau.json) and
[fresh](../../../properties/reports/float-plateau-fresh.json) runs
preserve the first difference per worker and subset. The raw tuple order
and Boolean suffix vary. Results exclude non-default rounding modes.
