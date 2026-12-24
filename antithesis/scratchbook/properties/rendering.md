# Rendering and failure ownership

The [prior inventory](../existing-assertions.md) at 0601f8be lacked
cross-wrapper replay. The pinned frontend [maps silently or prints a
call](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/base.py#L223-L295)
and [dispatches nested draws](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/test_case.py#L185-L271).

At seed zero, budget one and increment two, save digits seven and two
as `AAIAAAAACgEAAAAHAAoBAAAAAg==`.

* F437 integrity. Compare call, quiet, map, repr, silent and nested
  histories. Break the source printer on replay. Check it preempts
  the mapping function only on the reporting path.
* F438 recovery. Catch the error. Require the suffix callback and
  both choices. Record empty reported arguments and missing failure
  text as a shared issue. Repair the printer on the same blob.
* F439 wildcard. Move repr across a composite boundary. Prove that
  outer silence cannot bypass the inner printability check by recording
  entry and flipping the suffix predicate before and after repair.

[Driver](../../../baselines/python_history.py#L1192-L1252),
[model](../../../properties/public_history.py#L2735-L2785),
[primary](../../../properties/reports/public-rendering.json) and
[fresh](../../../properties/reports/public-rendering-fresh.json).
Scope is single-line digit rendering and generate-only failures.
