# Lower bounds and infinity admission

[Public law](../../../properties/public_history.py#L4044-L4090),
[driver](../../../baselines/python_history.py#L2063-L2091) and
[direct replay](../../../properties/direct_floors.py). Use k=2, seed
zero and budget one. Each public call constructs its own tuple generator.
Each completed tuple must retain the Boolean suffix. The direct worker
persists across calls and must handle a valid control on the same tape
before receiving credit for rejection.

* F494 integrity. [Remapping](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1326-L1338)
  reroutes a nonzero result inside the exclusion band. Compare disabled,
  opposite, enabled, inside, across, signed and minus-zero. Change the
  predicate at the smallest positive normal. With a floor of minus the
  smallest subnormal the adjusted floor and projected value are −0.
* F495 recovery. [Finite clipping](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws.rs#L124-L150)
  changes admission for AAIAAAACAAAAAAAA8EcBAQ==. Compare disabled,
  finite-only, retry and direct. Compare neighbor and clipped on
  AAIAAAACAQAA4P//70cBAQ==. Infinite and no-infinity control the
  interpretation of the infinity flag.
* F496 wildcard. [Constructor validation](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/numeric.py#L206-L236)
  distinguishes closed, excluded, only-infinity and empty. The last
  fails before the tuple or runner is entered. Widen, wide-power and
  wide-infinity use the same raw tapes at width 64. Use
  AAIAAAACAAAAAAAA8H8BAQ== for positive infinity.

Compare [public](../../../properties/reports/public-floors.json) and
[direct](../../../properties/reports/direct-floors.json) reports with
[public](../../../properties/reports/public-floors-fresh.json) and
[direct](../../../properties/reports/direct-floors-fresh.json) repeats.
Supplied replay omits nodes in original Python. Check constraints
against a separate generated example before comparing direct traces.
No inference about arbitrary float generation or shrink schedules.
