# phase-visibility — An explicit failure can hide the generated exception but leave its observation

Safety · High confidence · Original Python at 32125f28

Select observation phases independently of execution phases. Compare
callback values, ordered test-case observations, reproducer hints and
reported exceptions separately. A generated final observation survives
even when the explicit failure wins deduplication at the same origin.

## Witness

Use hegeltest 0.6.1 with libhegel 0.53.8. Under `hegel.observe`, call
`hegel.run` with seed 0, test_cases 1, database `""`, quiet verbosity,
stop_on_first_failure False, report_multiple_failures True and phases
explicit, generate and shrink. Pass `[ExplicitCase((7,), {})]` from
`hegel.explicit` and capture the reproducer argument. Draw
`x = tc.draw(g.integers(0, 1), name="x")`, record x and raise ValueError(x).
The explicit value lies outside the generated range to distinguish it
from all engine choices.

For all eight subsets of these phases as `observability_phases` I checked
the following on the pinned original.

- Calls were 7, six copies of 1, then 0 and 0. Explicit and confirmation
  callbacks did not each create observations.
- Retain generate 1 and shrink 0 in that order when selected. Always
  append phase None with value 0, even for the empty selection.
  Every test-case observation was failed and used argument key `x_1`.
- The sole reported exception was ValueError(7). The hint
  `AAEAAAAACgEAAAAA` encodes the generated 0. Replaying it with
  the same explicit case called the property once with 0, raised
  ValueError(0) and emitted neither a test-case observation nor a hint.

## Controls

Raising IndexError(7) at a separate site for the explicit case left
the calls, observations and hint intact. The reported order became
IndexError(7), ValueError(0). Turning off multiple failure reporting
in the original single-site case stopped at 7 with no event or hint.
I also checked both initial endpoints with seeds 0 and 3 in adjacent
domains starting at −2, −1, 0 and 1. The shrink probe took the other
endpoint and the final visit took the endpoint nearest zero.

## Evidence

At [d5c3c738](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python),
`hegel/settings.py:270–274` defines phase visibility.
`hegel/runner.py:468–474,493–497,526–555,646–667` captures a generated
hint, merges failure origins and gives blob replay priority.
`tests/test_runner.py:1232–1273` covers explicit origin ordering.
`baselines/python_history.py:123` selects every phase for the existing
histories. The [assertion scan](../existing-assertions.md) leaves the
intersection untested. No native score follows from this probe.

Open questions — None.
