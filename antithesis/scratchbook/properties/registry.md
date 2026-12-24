# Deferred registration

High priority. The [entry audit](../existing-assertions.md) at 2d1bc0bd
found no registry calls in the public histories. Integrity and recovery
reviews identified a shared deferred chain, with different obligations
for successful and failed lookups. The wildcard review supplied a separate
constructor selector. Exercise [the driver](../../../baselines/python_history.py#L822-L877)
and [the model](../../../properties/public_history.py#L1946-L2009) on
[primary](../../../properties/reports/public-registry.json) and
[fresh](../../../properties/reports/public-registry-fresh.json) seeds.
Each invocation creates a fresh class. Only sequential lookup is covered.

* F410 covers [deferred chains](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/recursive.py#L158-L194).
  For k=2, seed zero and budget one, replay choices 3 and 7. Reading
  the outer label before replacement yields factory log old, new.
  Reading the inner label instead yields old and interrupts after
  the first three. No read yields new, new and the suffix becomes three.
* F411 covers [factory validation](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/from_type.py#L436-L443).
  With the same recording, prepend two failed label reads. A missing
  retry changes the callback log even when all draws match. Warm the
  inner generator after repair to check that the outer failure did
  not leave a cached generator.
* F412 covers [optional constructor arguments](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/from_type.py#L352-L378)
  and [builds inference](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/from_type.py#L506-L551).
  Use the same input with recording 1, 3, 3, 2. Replacing a generator
  before or after inference keeps both threes but changes the suffix.
  Check the default, selector, interrupted singleton and changed failures.

The typed factories map integers into a local int subclass. Count
lookups separately from values. A passing replay requires four calls.
The source checks include observations, constraints and the complete
recording, including the extra simplest example at larger budgets.
Concurrency, long-lived registry growth and cross-version behavior
remain open. No claim about unrelated type resolution paths.
