# F521 · From positive infinity to a finite failure

Pinned Hegel d5c3c738, native/shrinker/floats.rs 102–118 and 176–239,
draws.rs 169–193. Integrity, recovery and wildcard review converged on
one interaction between the finite probe, rounding and tape reuse.
The protocol carries binary64 thresholds. Exact integer M+1 after parsing
is a separate question. No shared state, distributed coordination or
privilege boundary is involved.

Seed 25, budget 1, unbounded float. Fail at the largest finite binary32
value M. Both widths try zero, one and binary64 maximum from positive
infinity. Both accept the last probe. Width 32 saves raw 480ffffffbfffffc
after 19 improvements and width 64 saves M after 32. Raise the threshold
by one binary64 step. Width 32 keeps infinity with no improvement.

[Search and replay](../../../properties/float_infinity.py) checks that
generation reaches infinity, checks both verdicts and raw acceptance, and
reuses AAEAAAAC/P//+///D0g= across three changed windows or widths.
[Regression](../../../properties/test_float_shrink.py) replaces the raw
probe with M while preserving the callback. Both comparison and the
independent check reject it. Negative infinity and NaN remain open.

[First](../../../properties/reports/float-infinity.json) and
[fresh](../../../properties/reports/float-infinity-fresh.json) subset results.
