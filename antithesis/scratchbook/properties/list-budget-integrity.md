# list-budget-integrity — A repeated draw can follow a cached proposal

Safety · High confidence · F351 · Pascal generation at `6f639236`

For fixed lists, each larger valid budget must extend the exact trace.
After ten valid cases, check copied candidates against earlier ordered
choices, while allowing ordinary fresh draws to repeat those choices.
Copy each proposal from the original donor. Chaining proposals changes
the next tape even if its sum still satisfies the filter.

I ran `reference.record` with hegeltest 0.6.1 and libhegel 0.53.8,
seed 0, length four, bounds [2⁶², 2⁶² + 1], divisor one and budgets
9 through 15. Every run returned the corresponding prefix. Subtract
2⁶² from each integer to read the tapes below.

| Valid case | 9 | 10 | 11 | 12 | 13 | 14 | 15 |
|---|---|---|---|---|---|---|---|
| Tape | 0001 | 1100 | 1000 | 1110 | 1000 | 0111 | 0110 |

Cases 11 and 12 each differ from 10 in one slot and from each other in
two. Neither appeared earlier. Case 13 repeats 11. A global deduplication
mutation loses case 13. Compare every node and subsequent draw. Count
proposal hits and misses in a test build to distinguish copying from
coincidental equality.

Pinned `libhegel/src/native/test_runner.rs` at `d5c3c738`, lines 716–721,
3640–3652 and 3673–3706, gates mutation, retains the donor, and skips
cached proposals. Pascal's `products.pas:145–170,193–204` has a related
product loop. The [assertion scan](../existing-assertions.md) identifies
the missing Pascal list check. Constant lists in
`properties/list_total_budget.py:13–22` cannot distinguish donor choice.
This witness describes the oracle only.

Open questions — None.
