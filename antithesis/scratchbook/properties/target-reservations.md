# F525 · Target labels on replay

At d5c3c738 Python test_case.py 354–377 converts scores before
native/data_source.rs 557–574 checks finiteness and reserves a label
in the family. The [driver](../../../baselines/python_history.py)
runs the same program with each Python API. See the
[law and reports](../../../properties/README.md#target-reservations-f525).

Integrity and failure recovery give one safety law. A failed call
leaves the prior reservation state intact. The wildcard check
distinguishes labels é and e plus U+0301. Reverse the handle order.
The first successful registration, second invalid score, two collisions,
fresh label and final flag must all be reached. No score consumes input.
Retry checks the lifecycle of both labels and the clone branch.

For a one-level witness use AAIAAAAFAAAAAAEB, a clone then True.
Keep the root and child live. Catch NaN on the root, register on the
child, repeat NaN and attempt a duplicate from both. Removing the final
failure repeats all steps four times. Before repair native execution
stopped at the first score. The original observed all steps.

Sequential callbacks only. No cross-process coordination, contention,
authorization or compatibility claim. Retry count is observable at
budget one. Optimizer scheduling, simultaneous registrations and
exact escaping of arbitrary Unicode diagnostics require further work.
