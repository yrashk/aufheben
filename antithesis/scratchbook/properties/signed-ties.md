# F532 · Signed shrink order

[Subsets and evidence](../../../properties/README.md#signed-shrink-order-f532)
extend F531 to both signs. At d5c3c738 observer shrinking.rs 65–122
counts cached attempts and associates adoption with one candidate.
The integrity probe at seed 0, ±9 and threshold 3 sees binary candidates
2, 3, 6, 7 and 12. Recovery at ±4 and threshold 2 swaps the outcomes
of signed replay by reversing the predicate. The wildcard case at
±100 and seed 30 starts at −7 and adopts +7. The negative recording
comes from generation. At seed 0 it comes from a probe instead.

The model checks order, lifecycle, cache visibility and predicate
reversal for one stable failure origin. Separate investigations are
needed for multiple origins and changing draw shapes. This local,
single-threaded comparison does not test resource limits, security,
distributed coordination, concurrent mutation or version compatibility.
