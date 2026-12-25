# F531 · Shrink candidate ordinals

The [seven subsets](../../../properties/README.md#shrink-candidate-ordinals-f531)
exercise observer integrity, scheduler protocol, lifecycle and replay at
d5c3c738. The first primary program uses seed 0, budget 2, bounds 10..109
and threshold 23. Invocation 34 emits candidates 2–7, 11, 12 and 20.
Candidate 12 adopts 23. Candidate 20 passes at 21. The upper probe
fails at 109 without improving. Counting callbacks misses cache hits.

The integrity probe suggested translation. At seed 2, width 127,
moving 10 to 503 changes the initial failure offset from 72 to 68.
Preserve that case under relocated. Compare relative schedules for
the smaller shifts separately. Recovery checks the original blob
after raising and restoring the threshold. The wildcard probe at seed
0 on −100..100 found that a failing −7 can lose to +7 under absolute
value. Signed ties and predicate reversal remain open. These bounded
single-thread runs make no claims about resource exhaustion, concurrent
delivery, distributed coordination, security or version compatibility.
