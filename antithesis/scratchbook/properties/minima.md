# Alternating minima

High priority, safety and reachability. The [existing scan](../existing-assertions.md)
at 2133b671 identified the missing shrink phase in the walk histories.
The pinned [graph shrinker](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/graph_shrink.rs#L1-L37)
learns constraints from replays and requires a clean failing witness for
an edited value. Integrity, recovery and wildcard reviews identified
the shared minimum, unequal repair outcomes and a stricter second bound.

## Small witness

Use seed zero, budget one, generate and shrink, no database. Alternate
two paths drawing an integer in [0,100] and a singleton tag 2 or 3.
Throw KeyError on the first callback to activate graph handling. After
that throw ValueError at three or above on the left, seven or above on
the right. The [driver](../../../baselines/python_history.py#L243-L269)
labels spans explicitly. The [law](../../../properties/public_history.py#L1513-L1591)
checks both paths separately from each original graph, including the
one absent from the final observation.

| Variant | Replayed left and right | Raise left to four | Raise both by one |
| --- | --- | --- | --- |
| shared | 7, 7 | left fails | left fails |
| apart | 3, 7 | right fails | 29 passes |
| shared-bound | 9, 9 | left fails | left fails |
| apart-bound | 3, 9 | right fails | right fails |

F399 moves only the value span label. F400 raises the lower bound to nine
on the right only. Repair raises each threshold one past the value actually
replayed on its path. The flat control drops the right path and the initial
exception change. It replays three once and passes four times after repair.
The first flat shrink takes 20 original callbacks and 32 native callbacks
despite the same saved bytes. The tests merge the spans and remove the
bound independently. Both mutations change the verdict under shifted
thresholds.

See the [first](../../../properties/reports/public-minima.json) and
[fresh](../../../properties/reports/public-minima-fresh.json) histories.
Each capture is repeated before comparison. Check phase order, callback
tags, thresholds, initial reduction, version and independently predicted
replays. The report summarizes long histories and hashes the full traces.
The fixed alternation and seed are deliberate. A probabilistic scheduler
or a rare failing path need not give these minima.
