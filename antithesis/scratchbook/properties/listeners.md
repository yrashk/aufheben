# Listener lifetimes

High priority, safety and reachability. The [prior check](../existing-assertions.md)
at 2f7256c1 watches one stream. Independent integrity, recovery and wildcard
reviews identified overlapping registrations, an exception during delivery and
a child removing its parent's global registration. The [Python contract](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/observability.py#L124-L196)
specifies one removal per scope. Replacement timing and exception routing
are observations of 0.6.1 with libhegel 0.53.8.

Run [listeners](../../../properties/public_history.py#L1133-L1193) with
the [isolated driver](../../../baselines/python_history.py#L335-L444).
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
