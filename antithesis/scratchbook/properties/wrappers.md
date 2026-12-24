# Decorated methods

High priority. At 617d88e1 [the scan](../existing-assertions.md)
distinguished direct run tests from decorated calls. Python
[wrapper construction](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L782-L832)
copies both lists. [Decorator order](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L1044-L1080)
and [run entry](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/runner.py#L646-L678)
determine the snapshot used by a particular invocation.

* F422 integrity. With domain zero through two and budget one, add
  explicit three, create A and B, add four to A and five to the
  original, then create E. The first explicit failures are four, three
  and five, even if E runs first. Reverse the receiver binding style.
* F423 recovery. C and D inherit a zero recording. Add one to C and
  insert two during its first callback. Observe one then zero on the
  first invocation, two then one then zero next time. D keeps zero.
  Change the predicate, retry and restore. Swap and duplicate the
  input recordings to detect incorrect sorting or deduplication.
* F424 wildcard. Compare a bound method, an unbound positional
  receiver, an unbound keyword receiver and a missing argument.
  Check signature binding, entry count and error arguments separately.

The [driver](../../../baselines/python_history.py#L972-L1033) builds
new wrappers for each schedule. The [model](../../../properties/public_history.py#L2311-L2375)
predicts all calls and failure groups. See the
[primary](../../../properties/reports/public-wrappers.json) and
[fresh](../../../properties/reports/public-wrappers-fresh.json) results.
The keyword receiver defect is shared. Native statistics delivery is
open. Titles and counts are checked, timing text is excluded. These
synchronous calls do not cover fixture discovery by a test runner.
