# Calendar adjustment and silent zone draws

High priority. The [scan](../existing-assertions.md) at 5c3561fd found
no date or local time histories. The pinned engine
[breaks equal-distance ties toward the origin](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws/special.rs#L222-L249).
The Python frontend [draws the zone after the local time](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/temporal.py#L249-L256).

* F434 integrity. Seed zero and budget one, February 28 to March 1.
  Check that −1 in 1996 and +1 in 2000 select leap day **before**
  filtering. Exclude its weekday, reverse the allowed weekday list
  and select one month. A singleton leap-day recording alone would
  not prove a tie because the changed range moves the origin.
* F435 recovery. Seed four and budget one, whole hours in
  [00:00:01, 02:00:00]. Replace an offset of two hours by a constant.
  Choices 1,2,8 deliver suffix two. Minute precision with the offset
  generator instead preserves eight. Move the same recording to dates.
* F436 wildcard. Supply a bad zone after a narrower time bound.
  Distinguish rejection before the zone from its validation error.
  Truncate a valid recording after the zone to prove the preceding
  time draw completed.

[Driver](../../../baselines/python_history.py#L1168-L1187),
[model](../../../properties/public_history.py#L2652-L2732),
[primary](../../../properties/reports/public-calendar.json) and
[fresh](../../../properties/reports/public-calendar-fresh.json) compare
observations, signed choices, callbacks and replay failures. Fixed
offsets require no host zone database. Native execution beyond weekday
validation remains open.
