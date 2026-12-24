# event-accounting — Rejected observations and accepted statistics

Safety · High confidence · Python original at c0b96e64

A case observation keeps the last feature for each label. Run statistics
count the presence of an event once per valid case and every numeric
sample in that case. Preserve both summary rows when their labels coincide.

## Witness

I ran hegeltest 0.6.1 and libhegel 0.53.8 under `hegel.observe`. Set
seed 0, test_cases 1, database `""`, phases explicit and generate,
observability_phases generate, show_statistics False and
`explicit_cases=[ExplicitCase((3,), {})]`. Capture both TestCaseObservation
and the Hegel Statistics InfoObservation. Ignore durations.

```python
x = tc.draw(g.integers(0, 1), name="x")
tc.event("visit")
tc.event("visit")
tc.event("branch" + str(x))
tc.event_value("reading", x)
tc.event_value("reading", x + 2)
tc.assume(x != 1)
tc.event("accepted")
```

Callbacks saw 3, 1, 0. Explicit 3 produced no case observation.
The gave_up case had visit and branch1 as empty strings and reading 3.0.
The passed case had visit, branch0 and accepted as empty strings and
reading 2.0. Statistics reported one passing and one invalid case.
Visit, branch0 and accepted each reached 100%. Reading had count 2,
minimum 0, median 1, mean 1.00, p90 2 and maximum 2. Neither rejected
nor explicit samples contributed.

## Counterfactuals

- Move assume before the events. The rejected feature map becomes empty.
- Reverse the numeric calls. Rejected and passed readings become 1.0
  and 0.0. Both edits preserve the aggregate event statistics.
- Append `tc.event("reading")` after both numeric calls. Both readings
  become empty strings. The summary adds a reading frequency of 100%
  and retains the numeric distribution under the same name.
- Select no observation phases. Case observations vanish while the
  statistics record survives.

I checked all four bodies across seeds 0, 1, 4, budgets 1, 2, 4 and
both phase selections. In all 72 runs the accepted budget was filled
and the numeric count was twice the budget. At budget one, seeds 0, 1
and 4 produced one, three and five invalid cases respectively.

## Evidence

At [d5c3c738](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f),
`frontends/python/hegel/test_case.py:379–408` defines both calls and
skips explicit samples. `libhegel/src/native/test_runner.rs:3290–3308`
passes case status and recorded events to statistics.
`frontends/python/tests/test_test_case.py:222–230` exercises single
samples. The [assertion scan](../existing-assertions.md) identifies the
missing interaction. This probe covers generation with rejection and
makes no claim about failing, shrunk or replayed cases.

Open questions — None.
