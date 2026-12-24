# Zone source snapshots

The [entry audit](../existing-assertions.md) through e39b1eb7 lacked
[default replacement](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/temporal.py#L923-L992),
[zoned datetime lookup](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/temporal.py#L1211-L1273)
and the [bundled version](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/temporal.py#L314-L323).
Use k=2, seed zero and budget one for the smallest example.

* F452 integrity. Cross three zone keys with the initial generator,
  a new generator built against the extended source and a new default.
  Verify the key, suffix seven and default restoration on every retry.
* F453 recovery. Save UTC at hour two and seven as
  `AXicY2YAAi5GBnSKHQACFQAs`. Restore the previous default after
  construction. Compare that error with the successful draw after
  adding UTC to the captured source. Remove the failure predicate
  match and check four complete callbacks.
* F454 wildcard. Reverse a link with the same local version. Enable
  links or request the recorded name explicitly. Mutate the local
  version while checking the bundled release and restoring the
  process default after a rejected setter.

[Driver](../../../baselines/python_history.py#L1373-L1447),
[model](../../../properties/public_history.py#L3200-L3290),
[primary](../../../properties/reports/public-sources.json) and
[fresh](../../../properties/reports/public-sources-fresh.json).
Native zone registration and datetime lookup remain open. No
cross-thread ordering or host time zone release is asserted.
