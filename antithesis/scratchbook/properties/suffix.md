# Target search across changing draw sequences

High priority, safety and reachability. The [prior scan](../existing-assertions.md)
at c5e736e8 covers changes within a single choice. Integrity, recovery and
wildcard reviews identified length-sensitive ties, rejected improvements
and replacement of incompatible choices. The pinned optimizer
[extends a prefix](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/targeting.rs#L252-L266),
[restarts after length changes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/targeting.rs#L317-L380)
and [tests realized length on ties](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/targeting.rs#L383-L429).
[Choice resolution](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3534-L3577)
distinguishes probe replacement from stopping on divergence.

## Witness

Run [suffix](https://github.com/yrashk/aufheben/blob/2133b671da0e5808299d0e0a5453c4bfacfdee95/properties/public_history.py#L1450-L1511) through
the [public driver](https://github.com/yrashk/aufheben/blob/2133b671da0e5808299d0e0a5453c4bfacfdee95/baselines/python_history.py#L510-L534).
At seed zero draw x from 0 through 1000000. The first ten plain draws
have maximum m = 220065. Enable generation and targeting only.

* F396 grow, flat, drop. Score min(x,m) with budget 13. Adding a draw at
  x > m takes five from the twelfth plain stream over [0,9]. The tie
  leaves the next probe at m−1. Keeping the same length or deleting a
  singleton instead advances to m+3.
* F397 accept and reject. Score x and reject m+3 after scoring. With
  budget 14 the probes are [m], [m+1,5], [m+3,5], [m+1,5], [m+1,6].
  Only the last fails. Lowering the budget, accepting the third probe
  or flattening the peak each loses the failure. Replay reproduces once.
  Repair and ban both make four complete draws, but only repair passes
  the assumption. Extend interrupts the extra draw.
* F398 range and kind replace a singleton beyond the new bounds by one
  or true. Check actual types, constraints and retained suffixes. Retype
  requests a Boolean at a recorded integer and stops after the first draw.

The [first](../../../properties/reports/public-suffix.json) and
[fresh](../../../properties/reports/public-suffix-fresh.json) batches
share the minimal seed. The fresh batch includes zero through three
trailing singleton draws. With a trailing choice, insertion consumes
the first compatible value instead of drawing from fresh randomness.
Native Python errors on target scoring. Only unscored replay is comparable.
