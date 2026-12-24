# Optional fields and typed keys

High priority. The [scan](../existing-assertions.md) at 60269967 found
no comparison of these two [presence decisions](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/collections.py#L489-L511).
An [optional value](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/combinators.py#L345-L349)
can consume another Boolean. [Observation conversion](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/_observability.py#L78-L82)
reduces distinct keys to the same string.

* F416 integrity. Require integer 2 and allow string '2'. Use null for
  both. Seeds zero and four with budget one yield identical arguments
  but one and two fields respectively. Preserve typed pairs in the
  callback before JSON serialization. Swap key types and change the
  predicate. Check a non-null first value to identify the winner.
* F417 recovery. At seed four replace the nullable integer with a
  constant null or a required integer. Compare the shifted suffix,
  interruption and restoration with two nullable layers.
* F418 wildcard. Seed zero, budget 32, optional constant under an optional
  key. Two attempts return a dictionary without the continuation. Verify
  the whole probe sequence against the pinned version independently of
  the native trace. Equal minima leave a native shrink discrepancy open.

[Driver](../../../baselines/python_history.py#L909-L937),
[law](../../../properties/public_history.py#L2121-L2199),
[primary](../../../properties/reports/public-fields.json) and
[fresh](../../../properties/reports/public-fields-fresh.json) reports.
Restrict claims to these key types, nesting depths and seeds. The
observation loss is shared by both paths. No portable requirement to
discard typed keys is inferred.
