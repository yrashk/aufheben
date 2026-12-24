# F505–506 · Float stream consumption

High priority. Pinned libhegel 0.53.8 at d5c3c738, native state.rs
1271–1320, 3201–3237, 3883–3895, 4066–4081. The [law](../../../properties/float_stream.py)
uses hegeltest 0.6.1 with database disabled.

* F505 single and adjacent compare a power of two with the interval
  reaching its next binary32 neighbor. Longer adds the simplest case.
  Fresh changes the seed. Replay checks exact choices and bytes. Tighten
  excludes the raw choice even when rounding hid the difference.
* F506 last half, fallback and wide check both type widths at seed 109.
  Require a half-integral raw choice on either side of the fallback
  control and a different integer or Boolean when the category fails.

## Investigation log

The wildcard review found 67 versus 79 after a singleton versus a constant.
The integrity review isolated the floor at 2²³. The lifecycle review found
two distinct raw choices can both count as the same passing tuple.
[Changed predicate and negative controls](../../../properties/test_float_stream.py)
retain seed 0 and AAMAAAACSSINBQAA8D8ACgEAAABDAQE=. The rejection schedule
is a separate pinned callback check. The tuple worker lacks that assumption.
[First](../../../properties/reports/float-stream.json) and
[fresh](../../../properties/reports/float-stream-fresh.json) results count
overlapping histories. No distributional, concurrency or version claim.
