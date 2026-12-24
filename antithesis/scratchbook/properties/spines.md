# Recursive minima and replay progress

High priority, safety and reachability. The [prior scan](../existing-assertions.md)
at a488c95b identifies untested shrink and continuation interactions.
Integrity, recovery and wildcard reviews proposed changing the leaf cap,
inspecting forced choices and moving the repaired predicate into a filter.
The [recursive generator](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/recursive.py#L41-L126)
shares a leaf budget between subtrees. The [filter](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/base.py#L344-L361)
can ask for more input after the tree has returned.

## Witness

Use [spines](../../../properties/public_history.py#L1594-L1669) and
the [driver](../../../baselines/python_history.py#L539-L555). Seed zero,
budget 46, no database, generation and shrinking. Allow three leaves,
depth three and integers zero through nine. Require a subtree on one
side and a following integer of at least two.

* F401 left. Both paths return ((0,0),0) and two. The first original
  decision is false. Native Python records true followed by a target
  of two. Both real recordings reproduce on both engines. Reducing
  the leaf cap to one makes the extra choice observable through one
  branch call instead of zero. At a cap of two the original makes
  two branch calls but cannot complete the third leaf.
* F402 right and forced. At depths three and two the smallest right
  subtree has identical recording bytes. Check two forced branch
  decisions in the latter run. Clearing just one forced flag fails
  the independent choice validator.
* F403 repeat, deeper, shallow, two, one, mirror, raise and filter
  run separately on each orientation. Lowering depth to one reaches
  a single branch. Raising the threshold or mirroring the predicate
  permits four completed draws. Applying the larger threshold in
  a filter interrupts all four continuations after the tree.

Validate complete tree choice streams independently, predict the
minimum and serialize the eleven records, including both the size
decision and stop marker. The [first](../../../properties/reports/public-spines.json)
and [fresh](../../../properties/reports/public-spines-fresh.json) witnesses
summarize long traces with counts of interruptions before and after
the tree. Exact comparison and the digest include all callbacks and
events. The selected inner seeds reach both orientations. These
results do not establish arbitrary recursive shrink behavior.
