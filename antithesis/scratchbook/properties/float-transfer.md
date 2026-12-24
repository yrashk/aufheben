# Float transfer

[Law](../../../properties/float_transfer.py) and [controls](../../../properties/test_float_transfer.py).
Use seed 1578101, first example, narrow tuple
`AAMAAAACAQAAAAAA8H8CAAAAEAAA8D8BAA==`. The two scalar reductions
separate missing float support from missing tuple support.

* F485 integrity. [Raw float words](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/database.rs#L216-L232)
  preserve sign and the quiet bit. Compare scalar, wide, narrow, quiet
  and exclude_nan. Flip only the predicate's quiet bit on original Python.
* F486 recovery. [Width conversion](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws.rs#L156-L176)
  rounds both midpoint parities. Compare tie, wide, narrow and raw_bound.
  Require rejection even when the projected result fits. Retry unchanged.
* F487 wildcard. [Overflow](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws.rs#L178-L193)
  maps positive powers of two above binary32 range to the finite lower
  endpoint. Compare large, overflow, floor and overflow_bound.
  Nonzero mantissas and negative overflow remain open.

[Primary](../../../properties/reports/float-transfer.json) and
[fresh](../../../properties/reports/float-transfer-fresh.json) results
retain the first error per subset. The pinned callback exposes no replay
nodes. The model checks them separately. Initial model errors assumed
uncompressed output and a subnormal minimum even with a floor of one.
The pinned generated constraints and shorter compressed packet resolved
both discrepancies. Mutations change callback bits, suffix, raw value,
acceptance and recovery independently. No generator ranking changes.
