# rule-weights — Changing the rule weights preserves recorded indices

Safety · High confidence · Original Python at e644ab78

Use a sequential `Machine(tc).steps(1)` with rules A then B. Append each
rule name to a path. Reject the first r attempts with tc.reject(), then
append each completed name to a separate list. Register an always_run
invariant recording both lengths. After machine.run(), draw suffix y
from integers(0, 9) and raise ValueError(y).

## Witness

I used hegeltest 0.6.1 and libhegel 0.53.8, database disabled, generation
only, seed 7, one test case and r = 1. Weights (1, 9) and (2, 18) both
produced AB, suffix 2 and the same captured hint
`AXic42YAAi5GIOHAyMgIZTIwMiA4QAaMyQQAEA0AhA==`.
Fresh generation with (9, 1) produced AA and suffix 0. The observed
second selected index changed from 1 to 0 and the following Boolean
changed from ordinary to forced. Each failure took six callbacks.

Replay the captured hint under (9, 1). Record the invariant at startup,
after every attempted round and on exit. Each pair below counts attempts
and completions.

| r | Path | Invariant pairs | Suffix |
|---|---|---|---|
| 0 | A | (0,0) (1,1) (1,1) | interrupted |
| 1 | AB | (0,0) (1,0) (2,1) (2,1) | 2 |
| 2 | AB | (0,0) (1,0) (2,0) (2,0) | 2 |

Without rejection the next continuation becomes a forced stop and the
suffix encounters a Boolean. Rejecting twice instead lets the recorded
false stop end a machine with no completed rule. As a control, removing
B entirely with r = 1 changed the replay path to AA and kept suffix 2.

I changed the assertion from failing when y equals 2 to requiring a
completed rule as well. Both predicates produced four interrupted
callbacks at r = 0 and one failure at r = 1. At r = 2 the change turned
one failure into four complete passing callbacks and DidNotReproduce.

## Evidence

At [d5c3c738](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f),
libhegel/src/native/core/state_machine.rs lines 486–520, 605–618 and
672–726 cover continuation, rejected rounds and weighted selection.
Python stateful.py lines 405–444 drive sequential checks. Python
test_stateful.py lines 176–195 cover registration and invalid weights.
The [assertion scan](../existing-assertions.md) identifies F356 as a
single-rule pool test. This probe supplies no native or concurrent score.
