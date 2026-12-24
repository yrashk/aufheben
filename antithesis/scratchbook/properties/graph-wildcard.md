# graph-wildcard — An extra clone leaves earlier graph children readable

Safety and reachability · high confidence · Python original at 8df6cf15.

Use seed 0, three cases, empty database path, generate phase only, quiet
verbosity and nondeterminism strictness, stop on first failure and disable
multiple failures. Capture the reproducer. In each callback create two
clones A and B of the root before drawing. Draw singleton integers 1 on A,
2 on B and 3 on the root, in that order. Run on one thread.

With hegeltest 0.6.1 and libhegel 0.53.8, raising KeyError("old") on every
visit gave a flat recording after six calls. Switching to IndexError("new")
from call two gave a graph after 32. Replay each recording with child
bounds [−10, 10] and raise KeyError after the listed operations. C is an
unused third clone of the root created immediately after A and B.

| Replay after creating A and B | Graph | Flat |
| --- | --- | --- |
| Draw B, A, root | 2, 1, 3 then failure once | 2, 1, 3 then failure once |
| Create C and raise immediately | Failure once | Failure once |
| Create C, draw B, A | 2, 1 then failure once | No completed draws on four visits |
| Create C, draw B, A, root | 2, 1 on all 29 visits | No completed draws on four visits |

All exhausted runs raised DidNotReproduce. Log each clone return before
drawing. Every visit returned C where requested. The last row's verdict
alone hides both completed child draws.

The [flat replay](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/replay.rs#L561-L622)
shares live recordings across handles. The [graph path](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/replay.rs#L638-L668)
creates a separate live set for each child. F280 tests a mismatched clone
on a flat tape and F376 tests a trailing graph draw. Neither checks earlier
children after the parent diverges. Native parity remains open.
