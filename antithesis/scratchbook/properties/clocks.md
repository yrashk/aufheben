# Wall times and UTC windows

High priority, safety and reachability. The [prior scan](../existing-assertions.md)
at 491ca47e covers generation without a recorded continuation. Integrity,
recovery and wildcard reviews supplied the repeated time, skipped time
and nonintegral offset cases. The pinned [fold and gap checks](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/temporal.py#L1151-L1176)
round trip the time through UTC. The [draw methods](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/temporal.py#L1274-L1318)
distinguish wall bounds and instant bounds.

The [driver](../../../baselines/python_history.py#L583-L625) supplies
a single UTC offset jump or a fixed offset. It uses no host time zone
rules. The [model](../../../properties/public_history.py#L1776-L1856)
predicts the offset, fold, UTC instant, local round trip, subsequent
Boolean and complete choice payload. Each source recording is captured
before replay and compared again with the same input.

## Witnesses

* F407 fold. With seed one and budget one, draw midnight on 1 January
  2000. At 00:30 UTC the offset changes from zero to minus one hour.
  Both occurrences are possible. The two Boolean choices are true and
  false. Requesting the later time consumes neither, giving the next
  draw true. Change the predicate or reverse the jump.
* F408 gap. Move the offset from zero to plus one hour at 23:30 UTC
  the day before. Midnight round trips to 01:00. Disallowing imaginary
  times stops before midnight returns. Reversing the jump uses the
  only Boolean to select the repeated midnight. Selecting the later
  occurrence explicitly leaves the Boolean available.
* F409 instant. With seed zero and budget three, use UTC bounds 00:31
  and 01:30. Require whole local hours. Offsets +00:30 and +00:29
  reach opposite endpoints. The midpoint has no valid hour. Increasing
  the smaller offset by one microsecond also loses the lower endpoint.

See [first](../../../properties/reports/public-clocks.json) and
[fresh](../../../properties/reports/public-clocks-fresh.json) reports.
All native cases error at ZonedSpec. No conclusion about a particular
time zone database or about native offset arithmetic follows.
