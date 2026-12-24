# Profile changes across wrapper calls

Use seed zero, budget one, k=2. Check the
[driver](../../../baselines/python_history.py#L1634-L1696) against the
[model](../../../properties/public_history.py#L3568-L3612).

* F464 integrity. The [wrapper](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L799-L826)
  resolves a live default at each call. Switch seed zero to one after
  the first failure. Compare with a captured settings value and a seed
  override. Exercise [CLI precedence](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L940-L950)
  with both the old child and the new source.
* F465 recovery. A failed [profile change](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/settings.py#L382-L427)
  must preserve the last valid source. Compare subsequent calls, default
  and derived fields. Fix the missing native diagnostic separately.
* F466 wildcard. Disable phases and select quiet output. A
  [recording](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L372-L408)
  must still reach the printer. Compare calls, observations and notes.
  Replace AAEAAAAACgEAAAAH with AAEAAAAACgEAAAAF under the new predicate.

See [primary](../../../properties/reports/public-profiles.json) and
[fresh](../../../properties/reports/public-profiles-fresh.json) scores.
Profile names are process-local. Environment and file precedence and
concurrent changes are open questions outside this schedule.
