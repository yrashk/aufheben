# list-recovery — A short tape cannot poison the next replay

**Safety, high confidence.** Parent law `list-total`. Within one JSON-lines
process, replay `cancel`, substitute the consumed `window` blob into that
same request, then replay `cancel` and `repair`. Require an exact failure,
an error without an event, the same exact failure, and an exact pass.
Check nodes, constraints, verdict and canonical blob on each valid request.
Allow worker-specific error text.

At 7bf04c28, `properties/list_total.py:35–72` constructs both tapes. Seed
zero gives [2⁶², 2⁶², −2⁶², −2⁶²]. The shortened tape ends after a partial
sum of 2⁶³. It is valid for the two-element program, so this targets missing
choices after a wide prefix. A leaked sum would turn the retry into rejection
under divisor 2¹⁰⁸⁷ + 1. For example, `implementations/cobol/worker.cob:1056–1065`
calls `implementations/cobol/recordings.cpy:111–133`, which clears the sum
and canonical output before reading choices.

The [assertion scan](../existing-assertions.md) covers individual successes
and errors. In the discovery checkout `properties/test_list_total.py:154–171`
ends the last invalid sequence by closing stdin. The missing assertion is
exact successful recovery on that same process. Observe each response through
`properties/conformance.py:11–16`. Restarting would conceal stale state.

A local discovery probe using `list_total.campaign` and
`replay_difference(..., exact_blob=True)` matched this sequence on all twelve
configured paths for seeds 1525101, 1525259 and 0. Seed zero repeats one
history. This probe adds no ranking points. No open questions.

The executable recover subset isolates the three-request retry. The
changed-predicate pass is scored separately as repair on the paired cut.
