# Annual wall-time rules

The [driver](../../../baselines/python_history.py#L1815-L1866) reads a
structured zone. The [model](../../../properties/public_history.py#L3739-L3804)
uses ordinary calendar arithmetic. Replay AAEAAAAACgEAAAAH with k=2,
seed zero and budget one. First close the missing native add_zone path.

* F473 integrity. Compare [Julian and zero-based dates](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/temporal.py#L371-L426)
  in common and leap years. With a negative clock, read a wall time
  on the preceding date. Check invalid fields independently of storage.
* F474 wildcard. Check [resolve and offset_at](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/temporal.py#L873-L912)
  for a negative shift and the opposite shift at the end of the season.
  Try both fold bits. Compare the microseconds just inside and outside
  each edge. Count back from November for the last weekday in October.
* F475 recovery. Reject duplicate transitions when [installing a zone](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/temporal.py#L795-L806).
  Read the same name after rejection, valid replacement and restoration.
  Change the predicate to require a unique reading.

[Primary](../../../properties/reports/public-annual.json) and
[fresh](../../../properties/reports/public-annual-fresh.json) scores.
Only synthetic northern-hemisphere seasons are modeled here. Loading
binary data, lazily declared names and oracle sampling remain open.
