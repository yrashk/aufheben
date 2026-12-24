# Competing targets

High confidence, safety and reachability. The [prior scan](../existing-assertions.md)
at 1459e608 covers one-label optimization. Integrity, recovery and wildcard
reviews proposed opposite endpoints, a rejected step followed by a second
objective and a valid losing probe improving another score. The common
invariant is that each eligible label retains its own best choice while
all probes consume the same valid-case budget.

The pinned [optimizer](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/targeting.rs#L275-L318)
sorts keys and reads each best choice at the start of its climb.
[Score updates](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3155-L3158)
depend on validity. The [Python call](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/test_case.py#L354-L377)
allows multiple distinct labels. The observed lexical order is specific to
the pin. No claim about nondeterministic targeting or larger interleaved runs.

## One-draw witness

Use [competition](https://github.com/yrashk/aufheben/blob/c5e736e84794521c6dd745a6c7be5ce048502ecd/properties/public_history.py#L166-L223) with
[the driver](https://github.com/yrashk/aufheben/blob/c5e736e84794521c6dd745a6c7be5ce048502ecd/baselines/python_history.py#L547-L556), seed zero,
budget 16, database disabled and generate plus target. Draw x from
[0,1000000]. The largest of ten plain draws is m = 220065. Score the
negative distance from a center for each label.

* F389 transfer, down, omit, reject and hit. Centers m and m+1 give
  probes m, m+1, m−1 then m+1, m+2, m. Fail at m+2 and replay after
  removing scores. Omitting the second score at m+1 repeats the first
  three probes. Rejecting m+1 gives the same draws at budget 14 with
  two rejections. A center at m−1 exercises downward transfer.
* F390 declaration, exchange, miss and collision. Register U+00E9 before
  U+0065 U+0301. Reversing calls preserves the trace. Reassigning peaks
  changes probes to m, m+1, m+3, m, m, m+1. Merging the labels produces
  a validation error before any observed case.
* F391 floor, refund, starve, short and handoff. With opposite endpoints
  a rising first label can use all remaining cases. Reject m+1 to force
  a downward probe and then the other label. Failure at one requires
  budget 14. At 13 the last draw is zero.

Single, plain, repair and plain-repair variants use the exact bytes verified
against each original hint. See [first](../../../properties/reports/public-competition.json)
and [fresh](../../../properties/reports/public-competition-fresh.json) histories.
Native Python lacks target. Replay controls without scores agree. Neither
batch measures worker support.
