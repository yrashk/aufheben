# list-integrity — Equal totals preserve recording order

Safety · High confidence · Parent law `list-total` · Discovery at `7bf04c28`

Replay a fixed list and its interleaved permutation. At full length both
must fail at zero. Always compare ordered draws, integer nodes and the
canonical blob of the consumed prefix. At length two the verdict must
follow that prefix alone, even when the two full recordings have equal sums.

For seed zero take x = 2⁶², bounds [−x, x], divisor 2¹⁰⁸⁷ + 1, failure
window [0, 0] and observed rejection. Use the full source blob for each cut.

| Recording | Full sum | First two | Cut verdict |
|---|---:|---:|---|
| [x, x, −x, −x] | 0 | 2⁶³ | reject |
| [x, −x, x, −x] | 0 | 0 | fail |

The [assertion scan](../existing-assertions.md) covers the first order in
`properties/list_total.py:35–72`. The paired permutation is missing there.
Generate it by interleaving each prefix value with its negation. Require
distinct full blobs and the divergent cuts. Sorting before consumption or
filtering on the full tape would lose this distinction. Shift the failure
window to [1, 1] to separate pass from rejection.

The four unshifted probes matched pinned reproduction
(`properties/counted_replay.py:161–171`) and both Python callback paths
using the comparison in `properties/list_total.py:81–95`. Only the first
cut missed the assertion on all four attempts. The writer in
`properties/list_prefix.py:40–47` produced four distinct blobs.
This discovery probe establishes no additional worker score.

Open questions — None.
