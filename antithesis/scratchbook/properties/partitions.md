# Splitting multiple replay failures

The [driver](../../../baselines/python_history.py#L1750-L1810) assigns
indices to leaf exceptions by identity. The [model](../../../properties/public_history.py#L3671-L3736)
assigns them by occurrence before projecting each partition. Use seed
zero, k=2, budget one with AAEAAAAACgEAAAAH and AAEAAAAACgEAAAAF.

* F470 recovery. After [replay](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L372-L408)
  suppress Alarm and check the group still carries the two-failure
  message. Repair seven before replay and require a bare error at five
  under the [single-failure rule](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L559-L569).
* F471 integrity. Surround the nested failure with duplicate recordings.
  Check [derive](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/errors.py#L101-L124)
  preserves leaf instances and note placement. Check each fragment's
  catchability and remove the middle failure without merging duplicates.
* F472 wildcard. Catch a real reject signal. A mixed group is a failure.
  Remove the ordinary leaf and require [control handling](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L256-L271)
  to retry it. Check both a surviving and a repaired second failure.

[Primary](../../../properties/reports/public-partitions.json) and
[fresh](../../../properties/reports/public-partitions-fresh.json)
runs cover CPython 3.12. The generated groups use synchronous errors.
Task cancellation and traceback identity remain outside this law.
