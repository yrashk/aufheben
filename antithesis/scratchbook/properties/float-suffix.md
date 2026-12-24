# F524 · Conditional suffixes in NaN reduction

Pinned d5c3c738 native/shrinker/floats.rs 134–154 compares the actual
consumed choices. At seed 84, budget 1, draw a binary32 float and one
Boolean. Fail on NaN. Replacing 7ffdb2498bc19a4f by canonical NaN
keeps the two-choice tape AAIAAAACAAAAAAAA+H8BAA== when both draws are
mandatory. Skip the Boolean for the canonical bits and the same probe
is accepted. Its recording is AAEAAAACAAAAAAAA+H8=. Requiring the
original payload rejects the shorter probe.

The [law](../../../properties/float_suffix.py) checks confirmation counts,
Boolean shape and minimization, actual raw tape bytes, interrupted attempts,
changed predicates and generation without shrinking. The [mutation](../../../properties/test_float_shrink.py)
keeps the shorter tape while marking its probe as tied. Both exact and
independent checks reject it. Recovery review found that restoring an
unforced suffix exhausts four times. A probability-one Boolean restores
True and reproduces once. Integrity review also found this shortening
with a fixed integer. Wildcard review identified changes of choice type
and rejection, which remain outside the Boolean law.

[First](../../../properties/reports/float-suffix.json) and
[fresh](../../../properties/reports/float-suffix-fresh.json) score each
subset independently. Requiring a successful control before and after
an exhausted replay distinguishes unsupported workers from recovery.
