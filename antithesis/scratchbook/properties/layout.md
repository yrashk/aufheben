# Filtered documents

The [driver](../../../baselines/python_history.py#L1594-L1627)
and [model](../../../properties/public_history.py#L3512-L3565)
use seed zero, k=2 and budget one for the smallest generated case.
Replay AAMAAAABAAEBAQA= on each path.

* F461 integrity. The [filter loop](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/generators/base.py#L343-L368)
  must discard a rejected attempt's output while consuming its choice.
  Accept the first false and check the suffix moves. Remove the first
  choice entirely and check the accepted attempt's index.
* F462 recovery. Commit inner output and abort the parent. A late
  commit must leave nested slots disabled even when both texts are empty.
  Observe slot flags before and after finish. Compare with direct slots.
* F463 wildcard. Use the [document width](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python/python/hegel/pretty.py#L207-L299)
  exactly and one below. A late write to a disabled direct slot must
  preserve the first output. Omit the write to isolate the failure.

[Primary report](../../../properties/reports/public-layout.json)
and [fresh report](../../../properties/reports/public-layout-fresh.json).
The law uses ASCII padding and synchronous callbacks. Explicit comments,
custom indentation and shared printers across threads remain outside it.
