# Serialized observation metadata

The [driver](../../../baselines/python_history.py#L1701-L1745)
and [model](../../../properties/public_history.py#L3618-L3668)
start at k=2, seed zero, budget one. The draw domain 0–3 gives
a rejected zero, accepted one and discarded failing two after three.

* F467 integrity. Compare [to_json](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/observability.py#L38-L65)
  with each saved metadata object. Check local process identity, count
  [assumptions](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/test_case.py#L314-L318)
  at one site and turn off storage. Native file support is the first gap.
* F468 recovery. Restrict [phase visibility](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/settings.py#L264-L274)
  independently of executed phases. Check final confirmation. Raise
  the threshold to make one a passing candidate and two the minimum.
* F469 wildcard. [Replay](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L372-L408)
  AAEAAAAACgEAAAAB and AAEAAAAACgEAAAAC extracted from actual callbacks
  with threshold two. Check the first misses and the second fails.

[Primary](../../../properties/reports/public-wire.json) and
[fresh](../../../properties/reports/public-wire-fresh.json) scores.
Choice logging is enabled. Concurrent writers, process crashes and
file retention remain outside this law.
