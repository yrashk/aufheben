# Paired signed zeros

[Law](../../../properties/zero_projection.py) and
[controls](../../../properties/test_zero_projection.py).
Start with seed 1582101 and AAMAAAACAAAAAAAA8EcC/////////8cBAQ==.
Positive 2¹²⁸ and a negative overflow with a full mantissa select
opposite endpoints. The final Boolean catches a displaced read.

* F499 integrity and wildcard. [Finite remapping](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1326-L1338)
  clamps after interpolation. Compare both, neither, floor and ceiling.
  Widen to recover the original finite values. Swap the sign predicate
  and replace one callback or the raw nodes independently.
* F500 recovery. [Replay the selected choices](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws.rs#L149-L175)
  as ordinary zeros using returned and crossed. Tight_floor and
  tight_ceiling require an exact control and retry on the same worker.

[Primary](../../../properties/reports/zero-projection.json) and
[fresh](../../../properties/reports/zero-projection-fresh.json) histories
use 23 distinct parameter sets. Raw zero subsets repeat packets when
the two exponent draws change. These are replay tests only.
