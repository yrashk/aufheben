# float-boundary — A unit search step lands halfway between two binary32 values

Safety and reachability · high confidence · Python original at 32125f28.

Run seed 0 with database disabled, 12 valid cases, generate and target
phases only. Capture the reproducer with `print_blob=True`. Draw x from
`floats(A, A+16, width=w)`, call `tc.target(A-x, "gap")` and raise
`ValueError(x)` when x equals A+1. Record offsets x−A.

| A | Binary32 calls 11 and 12 | Binary64 calls 11 and 12 | Binary64 failure blob |
| --- | --- | --- | --- |
| 16777216 | 0, 0 | 0, 1 | `AAEAAAACAAAAEAAAcEE=` |
| 16777218 | 0, 2 | 0, 1 | `AAEAAAACAAAAMAAAcEE=` |

Verified both rows on hegeltest 0.6.1 and libhegel 0.53.8. Budget 11
passes at both widths. Generation alone passes at 12 and gives binary32
offsets 6, 14 on those calls. The [search](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/targeting.rs#L454-L466)
tries a unit increment after replaying the best score. The [frontend draw](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws.rs#L159-L185)
rounds a finite binary32 result. Consecutive representable numbers are
two apart here. Ties go to the multiple of four in each row.

Reading the last eight decoded bytes as little-endian binary64 gives
16777217 and 16777219. Both blobs reproduce once at width 64. At width
32 the old predicate misses after four draws at offset 0 or 2 respectively
and raises `DidNotReproduce`. Changing the failure to that rounded value
reproduces in one draw. Always rounding ties downward would lose row two.

The retained `implementations/python/tests/test_generators_numeric.py:112–132`
checks representability and simple shrink results. Existing width replay
starts with a supplied tape. This pair checks the target step that creates
the tape and exposes both rounding directions. Native parity remains open.
