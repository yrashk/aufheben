# F523 · Tied replacements during scalar float reduction

Hegel d5c3c738 native/shrinker/floats.rs 122–159, native/core/choices.rs
788–796 and 837–913. Integrity and recovery review agree on seeds 84 and
324. Wildcard review found an important scope limit. Skipping a Boolean
suffix on canonical NaN can make the same probe a strict improvement.
That variable-length case remains open. This law fixes one raw choice
and checks the recorded observation and replay protocol.

At seed 324 and budget 1 the initial negative signaling NaN has bits
fff7e8e054619116. Failure on any NaN saves AAEAAAACAAAAAAAA+H8=.
Requiring the original payload keeps AAEAAAACFpFhVODo9/8= instead.
Neither reports an accepted attempt. The original sign must survive
when the payload is required. [Program](../../../properties/float_nan_tie.py)
checks the ordered prefix, the fifth probe, both controls and replay
counts. The [mutation](../../../properties/test_float_shrink.py) marks
the tied probe accepted. Exact comparison, trace validation and the
independent assertion all detect it.

[First](../../../properties/reports/float-nan-tie.json) and
[fresh](../../../properties/reports/float-nan-tie-fresh.json) measure six
subsets. The historical generator remains independently runnable.
