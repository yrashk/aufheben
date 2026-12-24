# Selection identity and continuation

High priority. At 44b40774 [the scan](../existing-assertions.md) found
ordinary selection checks but no public replay histories for these calls.
The [pinned code](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/collections.py#L624-L687)
pops positions and restores input order for subsequences.
[Driver](../../../baselines/python_history.py#L882-L904) and
[model](../../../properties/public_history.py#L2012-L2118) distinguish
reference identity, displayed values and continuation. Safety requires
the predicted order and suffix. Progress requires explicit checks for
interrupted, repeated and completed callbacks.

* F413 integrity. Seed zero, budget one, two equal lists. Replay 1,0,2
  under both generators. Clearing the source preserves the snapshot.
  Marking an object after construction changes its returned contents.
* F414 recovery. On that tape, sizes one through two interrupt before
  returning any list. Fixing the size at one gives the second element and
  suffix zero. Lowering it to zero leaves suffix one.
* F415 wildcard. With A,B,A and a positive suffix, the original can
  abandon shrink attempts inside selection. Preserve the 1,0,0,1 minimum
  and check changed thresholds after reducing the size. Removing the
  repeated A and using seed one with a binary suffix leaves equal counts
  but changes the second callback. Seed zero and upper bound four expose
  unequal counts with the same recording.

[Primary](../../../properties/reports/public-picks.json) and
[fresh](../../../properties/reports/public-picks-fresh.json) record
the mismatches. Native shrink scheduling and missing shrink observations
remain open. No inference about arbitrary iterators or concurrent mutation.
