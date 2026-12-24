# Listener lifetimes

High priority, safety and reachability. The [prior check](../existing-assertions.md)
at 2f7256c1 watches one stream. Independent integrity, recovery and wildcard
reviews identified overlapping registrations, an exception during delivery and
a child removing its parent's global registration. The [Python contract](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/observability.py#L124-L196)
specifies one removal per scope. Replacement timing and exception routing
are observations of 0.6.1 with libhegel 0.53.8.

Run [listeners](https://github.com/yrashk/aufheben/blob/1459e608fd9105fd00be09a711bd2238541cbd0d/properties/public_history.py#L1133-L1193) with
the [isolated driver](https://github.com/yrashk/aufheben/blob/1459e608fd9105fd00be09a711bd2238541cbd0d/baselines/python_history.py#L335-L444).
The shared first example in [both](../../../properties/reports/public-listeners.json)
[batches](../../../properties/reports/public-listeners-fresh.json) draws only
two at seed zero with budget one. Fail at two or move the threshold to three.
On failure replay the actual hint under the passing predicate.

* F385 parent/child. With one local and one global registration the joined
  child can remove the global one. Its next case has observation enabled
  but no delivery. Parent context exit also removes one local. Extra copies
  distinguish removing one from clearing all. Mutation tests change copy count.
* F386 body/delivery. Swapping before the first emission transfers that case.
  Swapping during delivery transfers the final failure but leaves the generated
  failure with its original recipient. Moving the swap kills this distinction
  in native Python where _native.py:468 captures recipients before the callback.
* F387 raise. The one unraisable exception preserves the six calls and saved
  failure. Native Python propagates RuntimeError on call one. Suppressing the
  raise in the original removes the hook event. An independent guard observes
  both runs. A final unobserved run detects leaks.

Compare ordered streams per callback and scope, including producer identity
agreement, choices, status, phase and summary title. Cross-sink ordering, timing,
statistics text and simultaneous emissions remain outside this model.

## Nested replay

F388, high priority. During [delivery](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/observability.py#L134-L139)
call [run](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L572-L667)
again once. The [driver](https://github.com/yrashk/aufheben/blob/1459e608fd9105fd00be09a711bd2238541cbd0d/baselines/python_history.py#L447-L508)
tags each recording by owner. The [law](https://github.com/yrashk/aufheben/blob/1459e608fd9105fd00be09a711bd2238541cbd0d/properties/public_history.py#L1192-L1228)
compares the complete ordered stream of the two local observers on one thread.
Unlike the scope law this includes registration order as observed on the pin.
No claim about concurrent callbacks.

At seed zero with budget one, fail on two in each run. Inside the observer,
save and replay the inner recording with a passing predicate. Its original
exception reaches the hook. Now save and repair the outer failure. Reversing
the owner tags is detectable even when the bytes match. Adding a draw of
five only to the inner case separates the bytes. Moving entry from final
failure to statistics changes observation order without changing calls.
Native Python never enters the statistics path. See [seed 1544101](../../../properties/reports/public-reentrant.json)
and [seed 1544259](../../../properties/reports/public-reentrant-fresh.json).
