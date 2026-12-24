# number-conversion — An integer score loses its lead at the binary64 boundary

Safety and reachability · high confidence · Python original at 1613ebcd.

Use seed 0, 12 valid cases, no database, generate and target phases,
`observe` and `print_blob=True`. Draw x from `integers(0, 1000000)`.
Call `tc.target(base + delta * int(x == 220065), "peak")` and raise
`ValueError(x)` for x equal to 220066.

Verified with hegeltest 0.6.1 and libhegel 0.53.8. All rows generated
0, 55520, 1217, 10013, 511, 220065, 947, 129978, 9287 and 5110.
Let B = 2⁵³. Compare the observed `target:peak` scores on calls 1 and 6
and the actual target draws.

| Base | Delta | Converted scores | Calls 11 and 12 | Result |
| --- | --- | --- | --- | --- |
| B−1 | 1 | B−1, B | 220065, 220066 | ValueError |
| B | 1 | B, B | 0, 1 | Pass |
| B | 2 | B, B+2 | 220065, 220066 | ValueError |

The [frontend](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/test_case.py#L371-L377)
converts each integer score to float. B+1 rounds to B. The
[engine](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/targeting.rs#L59-L78)
keeps the first case on a tie. Disabling targeting gives 64 and 7014
instead. Comparing scores as exact integers would lose the middle row.

Both failures saved `AAEAAAAACgMAAACiWwM=`. Replaying that blob under
the tied score still fails once at 220066. Moving the failure to 220067
delivers 220066 four times before DidNotReproduce. F363 varies the width
of the drawn float. This witness keeps integer choices fixed and changes
only the score calculation. Native parity remains open.
