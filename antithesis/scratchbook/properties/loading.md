# Zone loading and cache lifetime

Use k=2, seed zero and budget one. Replay AAEAAAAACgEAAAAH from
the version check. Compare the [driver](../../../baselines/python_history.py#L1871-L1953)
with the [model](../../../properties/public_history.py#L3807-L3878).

* F476 integrity. A [loader replacement](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/temporal.py#L821-L855)
  keeps a loaded zone and an undeclared miss. Declare the missing
  name first and check it retries instead. Direct installation can
  replace either outcome. Native offset lookup blocks this check.
* F477 recovery. Ask the first loader for an alias and make its target
  raise. Test cause identity and the ordered key sequence across
  [offset queries](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/temporal.py#L900-L912).
  Compare a missing target and a repeatedly failing direct key.
* F478 wildcard. [Install](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/temporal.py#L795-L812)
  fixed TZif bytes and a one-year oracle directly and via a loader.
  Check the probe timestamp and its position relative to the first read.
  Change a temporary [zoneinfo version](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/temporal.py#L742-L780)
  around first use.

[Primary](../../../properties/reports/public-loading.json) and
[fresh](../../../properties/reports/public-loading-fresh.json) results
exclude simultaneous requests, package fallback and nonconstant oracles.
