# F529 · Listener handoff

Pinned d5c3c738 observability.py 124–196 registers observers locally or
globally. runner.py 218–247 captures case metadata. test_runner.rs
356–371 and 3298–3306 separate phase accounting from report replay.

The integrity probe at seed zero, budget one, produced ordinal 6 in
the case and 1 in statistics. The wildcard probe moved registration
to a joined thread. A local listener in its parent did not enable
capture. The recovery probe changed the observer during delivery,
then raised. The old listener saw the case and the replacement saw
the summary. Require the original recording and four repair calls.
The [law](../../../properties/README.md#listener-handoff-f529) changes
one boundary at a time. A missing terminal summary fails the full trace.
Wall time, simultaneous dispatch, other versions, distributed operation
and security boundaries are outside these in-process schedules.
