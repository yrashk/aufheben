# Representatives and finite sampling

High priority. The [scan](../existing-assertions.md) at b9399849 left
open which equal value survives filtering. The pinned Python frontend
[removes a position before filtering](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/collections.py#L120-L161).
[Set admission](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/collections.py#L283-L316)
checks equality. [Samples](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/collections.py#L698-L741)
can retain repeated elements.

* F419 integrity. At seed ten and budget one, choices 1,0,0,4 select
  false before integer zero. Filter by type and check the representative,
  callback count and suffix. Swap the first two positions independently.
* F420 recovery. Excluding the final candidate two stops after three
  attempts. Removing its position choice stops after two. Splitting
  the duplicate into a separate value restores progress with suffix
  zero. A list sample exposes the remaining versus original index space.
* F421 wildcard. With seed zero and budget twenty, map positions onto
  false, negative zero and one. Reject Booleans. Four probes consume
  positions zero and two without returning the set. Change the sign,
  filter and threshold independently on the saved 0,0,0,1 recording.

[Driver](../../../baselines/python_history.py#L942-L967) and
[model](../../../properties/public_history.py#L2202-L2308) compare
all attempts, type tags, choices, observations, final failures and
recordings. See [primary](../../../properties/reports/public-representatives.json)
and [fresh](../../../properties/reports/public-representatives-fresh.json).
Native shrink execution and observation gaps remain open. The callback
sorts numeric members. Raw argument observations use small sets with
distinct hash buckets on CPython 3.12. No portable order is required.
