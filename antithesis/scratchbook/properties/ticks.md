# Signed temporal grids

High priority. The [scan](../existing-assertions.md) at 8a9f0aa1
found wall clock histories without comparisons between temporal
origins. The pinned engine [clamps the instant origin](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws/scalar.rs#L113-L147)
and [draws duration counts](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws/scalar.rs#L378-L407).
Python [validates offset granularity](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/temporal.py#L1706-L1760).

* F431 integrity. Seed zero and budget one. The last whole second
  before 1970 is the only permitted point. Both callbacks give
  −1,000,000 microseconds and suffix four, but the recorded counts
  are minus one for duration and zero for instant. Slide the upper
  instant bound by one microsecond and recheck millisecond rounding.
* F432 recovery. A fixed negative hour saves the same choices as a
  negative second of duration. Distinguish an invalid grid, a valid
  grid missing that choice and a valid quarter hour under a new predicate.
* F433 wildcard. The negative of 2^56 + 1 ticks is an odd signed count.
  Convert milliseconds to microseconds with changed bounds. Altering
  the recording through binary64 fits but changes the predicate.

[Driver](../../../baselines/python_history.py#L1139-L1163),
[model](../../../properties/public_history.py#L2557-L2649),
[primary](../../../properties/reports/public-ticks.json) and
[fresh](../../../properties/reports/public-ticks-fresh.json) compare
integer choices, returned microseconds, observation representations
and callback progress. No host clock or zone database is required.
Native validators remain open. Integer controls exercise transport only.
