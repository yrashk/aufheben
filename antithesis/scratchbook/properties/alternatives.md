# Alternative selection and rejection

At 7bead03d the [entry audit](../existing-assertions.md) had no
public history reaching nothing(). The pinned frontend
[normalizes alternatives before selection](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/combinators.py#L233-L337).
Check [empty draws](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/combinators.py#L78-L94)
and [deferred resolution](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/recursive.py#L158-L194).

* F440 integrity. With seed one, budget one and alternatives 2,3,4,
  save selector one and suffix seven as `AAIAAAAACgEAAAABAAoBAAAABw==`.
  A singleton returns its operand by identity and shifts the suffix
  to one. Flip the predicate to distinguish both consumptions.
* F441 wildcard. Wrap an empty middle branch. Check rejection at one
  and successful selection at two (seed four). Defer an empty first
  branch and check factory entry even when unselected. Consume an
  iterable to its end before reporting invalid input.
* F442 recovery, highest priority. Compare no-data rejection with
  wrapped rejection. Native Python loses the no-data exception.
  Check the selector stream and failure class before and after
  suppressing the filtering check. Exact diagnostics remain open.

[Driver](../../../baselines/python_history.py#L1258-L1306),
[model](../../../properties/public_history.py#L2791-L2869),
[primary](../../../properties/reports/public-alternatives.json)
and [fresh](../../../properties/reports/public-alternatives-fresh.json).
Bounds are small finite unions, generate-only and explicit replay.
The model leaves binary rejection order to the full differential.
