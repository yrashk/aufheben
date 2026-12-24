# Internet strings

The [audit](../existing-assertions.md) at 51a60ecf found no public
history for [these generators](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/strings.py#L521-L561).
All three native methods remain open. Use k=2, seed zero and budget
two as the smallest program. Preserve the original behavior separately
from any intended change to the upstream specification.

* F446 integrity. [Skipping labels](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws/internet.rs#L135-L169)
  leaves COM at length five. Check aa.COM at six and add a later label
  to distinguish skipping from stopping. The dot requirement in
  test_generators_strings.py:232 is violated on replay.
* F447 wildcard. [Total length validation](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws/internet.rs#L239-L249)
  rejects a 255-character address. Vary the split with the local part,
  draw both parts independently and recover the trailing seven.
* F448 recovery. [URL escaping](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/draws/internet.rs#L261-L345)
  consumes a flag even for é. Change the second flag under the old
  predicate and truncate it before the integer suffix.

[Driver](../../../baselines/python_history.py#L1331-L1349),
[model](../../../properties/public_history.py#L2968-L3071),
[primary](../../../properties/reports/public-internet.json) and
[fresh](../../../properties/reports/public-internet-fresh.json).
The generated cases exercise the first TLD only. General TLD selection,
shrinking and distribution remain outside this check.
