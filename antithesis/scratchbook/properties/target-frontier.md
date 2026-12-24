# Target frontier — which upper endpoint was the first winner?

Safety and reachability. High confidence on Python 0.6.1 and 0.53.8.

Additional discovery after 93f827d4 exposed two test setup mistakes.
F357 assumed a unique interior winner. F372 assumed the generation
prefix never included offset one. A target-phase assertion cannot
establish anything about a run terminated before that phase.

Use generate and target with database disabled. In the bounded rows
maximize x drawn from zero through 1000000+k−2 inclusive. Use at least
16 cases to see fresh generation after search. In the last row use
the half-bounded offset from [giant search](giant-search.md).

| Outer seed | k | Inner seed | First distinguishing event |
| --- | --- | --- | --- |
| 1538211 | 1719 | 12053 | The best warm-up value equals the bound. |
| 1538863 | 4038 | 57 | It lies one below. |
| 1539101 | 1024 | 7 | It lies one below. |
| 1539803 | 1726 | 506 | It equals the bound. |
| 1538517 | 823 | 392 | Offset one fails on generation callback five. |

Starting at H takes the path H, H−1. Starting one below takes H−1, H,
H−1, H, H−1. Reject H after scoring in that second path and expect
H−1, H, H−2. In all three cases compare the following phase and require
fresh generation. Marking the last repeated proposal as generation
breaks the independent check.

For the early failure, move the predicate from one to two. Alternatively
reject offset one. It is then rejected both before and during search.
Check valid budget, phases, scores, raw choices and confirmation callbacks.

Pinned [search steps](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/targeting.rs#L297-L375)
and [phase budget](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/targeting.rs#L159-L202).
The [earlier witness](target-search.md) bans an interior probe.
The new checks retain all five original programs in test_discovery_seeds.
