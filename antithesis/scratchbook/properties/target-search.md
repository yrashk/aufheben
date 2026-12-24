# target-search — A rejected score cannot seed the search

Safety and reachability · high confidence · Python original at 38177546.

Run hegeltest 0.6.1 with libhegel 0.53.8, seed 0, database disabled,
13 valid cases and phases generate and target. Draw one integer x from
[0, 1000000], log it, call `tc.target(x, "x")` **before** `tc.assume(x != ban)`.
Logging only successful calls would hide the rejected search probe.

The first ten calls were 0, 55520, 1217, 10013, 511, 220065, 947, 129978,
9287 and 5110. These suffixes came from isolated original Python runs.

| Change | Remaining callbacks in order |
| --- | --- |
| No ban | 220065, 220066, 220068 |
| Ban 220065 | 64, 129978, 129979, 129981 |
| Ban 220066 | 220065, 220066, 220064, 3937 |
| Generate only, no ban | 64, 7014, 7 |

All three search rows repeated identically three times. The rejected
warm-up maximum requires an extra draw to reach ten valid cases. Search
then repeats the best *valid* value. Rejecting its first upward step
instead triggers a downward probe, then fresh generation. Check exactly
13 accepted calls. At budget 22 the unfiltered run includes 64 as the
eleventh warm-up draw before repeating 220065.

The [schedule](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/targeting.rs#L159-L202)
uses valid counts. The [runner](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3155-L3161)
excludes invalid scores. The [optimizer](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/targeting.rs#L297-L375)
replays the winner before stepping in both directions. The retained
`implementations/python/tests/test_test_case.py:222–230` exercises target
calls without asserting search order. This witness covers one label and
callback values only. Observation phases and native parity need separate checks.
