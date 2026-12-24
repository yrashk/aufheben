# Exclusive float ceilings and raw admission

[Model](../../../properties/public_history.py#L4003-L4041) and
[public driver](../../../baselines/python_history.py#L2063-L2088).
Use k=2, seed zero and budget one. The Boolean suffix must survive.
The public draw begins on every attempt. The recorded span closes
only when the tuple is returned.

* F491 wildcard. Compare open-zero, projected, enabled and normal.
  The [Python generator](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/numeric.py#L244-L286)
  disables subnormals. [Remapping](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1326-L1338)
  tests the exclusion band before the final clamp. Zero bypasses the
  band and becomes a subnormal at the clamp. Replace the overflow tape
  AAIAAAAC/////////8cBAQ== with AAIAAAACAAAAAAAAoLYBAQ==. Only the
  latter requires enabling subnormals. Repeat at generated offsets
  with inside, excluded and restored.
* F492 recovery. Compare open-minus-zero, opposite and adjacent with
  open-zero. Invert only the sign predicate, then independently decrement
  the magnitude word or flip the suffix. Check the calls on every miss.
* F493 integrity. [Exclusive adjustment](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws.rs#L123-L138)
  crosses the normal threshold. Compare last-subnormal, cross, closed,
  past, stale and retry. The last two use direct values.

[Primary](../../../properties/reports/public-ceilings.json) and
[fresh](../../../properties/reports/public-ceilings-fresh.json) results
score observed Python behavior. Preserving the pinned inconsistency as
evidence leaves the intended policy for disallowed subnormal results open.
