# Overflow collisions

[Executable law](../../../properties/float_collision.py) and
[mutation checks](../../../properties/test_float_collision.py).
Replay the first example at seed 1578293. Both runs retain the
first mismatch per subset and worker in the [primary](../../../properties/reports/float-collision.json)
and [fresh](../../../properties/reports/float-collision-fresh.json) reports.

* F488 integrity and wildcard. The [binary32 conversion](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws.rs#L156-L193)
  distinguishes the predecessor of 0x47effffff0000000 from the midpoint
  itself. Positive and negative exercise both signs. Compare raw, collision,
  clipped and cancel. Swap raw nodes without changing equal callback values.
  Sign excludes the negative field and requires successful recovery.
* F489 recovery. [Mantissa remapping](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1323-L1338)
  can cancel to zero before clipping. Reduce clamp to scalar by deleting
  the positive sibling and Boolean. At maximum −1 the raw word
  0xc7ffffffffffffff must give −1. The prior validator accepted +0.
  Check its repair by injecting that output against the original bytes.
* F490 protocol. Keep the same blob `AAEAAAAC/////////8c=`.
  Compare minus_zero and plus_zero with predicates on the sign bit.
  Original Python reports one matching exception and four changed-predicate
  misses. Pin the observed zero sign here. Other compiler targets may
  differ on equal operands in floating-point min.

These are controlled replay probes. Generation frequencies, other
platforms and failure shrinking are outside this comparison.
