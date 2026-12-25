# F528 · Final case delivery

At d5c3c738, native test_runner.rs 2046–2072 requires the replay to
remain interesting at the same origin. Python runner.py 218–247
captures observations and observability.py 124–143 routes delivery.
The integrity, recovery and wildcard probes distinguish final delivery
from ordinary phase filtering. F375 varied exception origins. Here a
visit marker rules out republishing the first failure.

Safety requires no final case or new recording on strict abort.
Reachability requires a sixth-visit event with a stable predicate,
including under an empty mask. Compare the fifth visit as a control
and require four completed replay attempts after repair. Seed zero,
one case, bounds 0 through 9 produce 7. The uncorrected frontend
published four kinds of aborted case and suppressed the hidden stable
control. See the [law and evidence](../../../properties/README.md#strict-final-observations-f528).
This tests synchronous delivery on one thread. Registration during
confirmation and cross-thread routing remain separate questions.
There is no distributed or security boundary in this callback.
