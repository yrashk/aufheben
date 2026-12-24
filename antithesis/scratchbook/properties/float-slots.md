# F503–504 · Numeric slot identity

High priority safety and replay recovery. Pinned hegel d5c3c738,
libhegel 0.53.8 native draws.rs lines 86–191 and 253–280, state.rs
lines 1872–1875. Check the [law](../../../properties/float_slots.py)
and [negative controls](../../../properties/test_float_slots.py).

* F503 equal, adjacent and wide pair nonzero integers of magnitude
  1 through 127 with identical floats or one binary64 step farther
  from zero. Width 32 erases the difference only in the callback.
  As integer and as float require a valid control before and after rejection.
* F504 forced replaces the float slot with a Boolean of probability
  zero or one. Reread uses probability one half on the replacement.
  The canonical bytes, forced marker, integer and final bit are independent checks.

## Investigation log

The integrity review reduced F503 to AAMAAAACAQAAAAAA8D8ACgEAAAABAQE=.
The wildcard review found that ordinary Lua decimal printing loses the
low bit. Recovery suggested the forced replacement. The pinned callback
confirmed each history. Node metadata and output bytes are modeled
independently because supplied replay omits them. The adjacent predicate
fails at width 64 and stops failing at width 32. Precision loss and a
missing forced flag each break the event comparison.

[First](../../../properties/reports/float-slots.json) and
[fresh](../../../properties/reports/float-slots-fresh.json) runs cover both
orders, suffixes and envelope forms. Larger tuples and arbitrary compression
remain open. This sequential local boundary has no concurrency, distributed
coordination or cross-version claim. The subsets overlap prior replay evidence.
