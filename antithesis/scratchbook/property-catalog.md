---
commit: 7bf04c286104fe9c9631464c1f5195d930a754b3
updated: 2026-12-24
---

# Wide list replay

Targeted pass using [Antithesis Property Discovery](../../.agents/skills/aufheben-property-discovery/SKILL.md).
Three independent reviews yielded three safety obligations under one
[list-order law](../../properties/list_order.py). Local assertions run on every
history. See the [assertion scan](existing-assertions.md) and [scope](sut-analysis.md).
Lifecycle, protocol and idempotency overlap recovery. Resource limits are
tracked by list-total-budget. The remaining fixed focuses have no separate
observable in this serial, single-version protocol. No hosted workload ran.

### list-integrity — Equal sums preserve order

| Field | Evidence |
|---|---|
| Priority and type | High, safety |
| Property | Permuting a cancelling list preserves its total while changing the consumed choices. |
| Invariant | Always compare the full traces and canonical blobs. Cutting to two elements must distinguish the wide sum from zero. |
| Fault | [Reverse the returned elements](../../properties/reports/list-order-control-c.json) without changing the verdict. |
| Impact | A replay can show the wrong counterexample while appearing to reproduce the failure. [Evidence](properties/list-integrity.md) |
| Open questions | None |

### list-wildcard — Force an interior stop

| Field | Evidence |
|---|---|
| Priority and type | High, safety |
| Property | Raising only the minimum past the false marker must expose the cancelling suffix. |
| Invariant | Always check the marker value, forced bit, total, verdict and assertion reach on both sides. |
| Fault | Honoring an optional stop after it becomes forced would hide the failure. |
| Impact | A settings change can expose or conceal a counterexample. [Evidence](properties/list-wildcard.md) |
| Open questions | None |

### list-recovery — A short tape leaves the next replay intact

| Field | Evidence |
|---|---|
| Priority and type | High, safety |
| Property | A short tape must give an error without an event between two identical successful replays. |
| Invariant | Require exact valid controls before and after the error in the same worker. |
| Fault | Inject a rejected retry in test_stale_retry_detection. |
| Impact | A partial sum could leak into the next example. [Evidence](properties/list-recovery.md) |
| Open questions | None |

[Results](../../properties/reports/list-order.json) and [fresh histories](../../properties/reports/list-order-fresh.json)
cover twelve paths. The [public comparison](../../properties/reports/list-order-public.json)
excludes worker recovery. The [law index](../../properties/README.md#wide-list-totals-and-replay-order)
maps the three obligations to independently runnable subsets.
