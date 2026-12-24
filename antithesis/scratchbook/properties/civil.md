# Calendar spans and zone names

The [entry audit](../existing-assertions.md) at 5351da95 lacked
[span draws](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/temporal.py#L1784-L1912)
and [zone selection](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/temporal.py#L979-L1084).
Prioritize the missing native specs before interpreting downstream results.

* F449 wildcard. Seed zero, budget one and two negative days with
  −2⁶³ nanoseconds save `AXicY2YAAi5GIMHEwMXJAAcNUFF2AAgzALY=`.
  Remove the last unit. The positive magnitude becomes the suffix.
  Lower the cap by one and compare the adjacent recording. The original
  observation uses a float for the minimum and an integer for its neighbor.
* F450 integrity. In the same smallest example, draw minus two months
  and minus three days. Widen both signs and insert a Boolean. Flip it
  to reverse both fields before the same zone and digit. Rename fields
  under mixed signs and check canonical order.
* F451 recovery. Seed three and budget one draw UTC and five. Compare
  a reversed list, a loaded object, explicit bundled narrowing and
  replacement with Etc/UTC. Record the partial callback after a span.

[Driver](../../../baselines/python_history.py#L1354-L1368),
[model](../../../properties/public_history.py#L3074-L3197),
[primary](../../../properties/reports/public-civil.json) and
[fresh](../../../properties/reports/public-civil-fresh.json).
Scope is generate-only plus explicit replay. Host zone database content
outside the named keys and DST transitions are excluded.
