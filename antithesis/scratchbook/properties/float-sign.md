# F522 · Negative infinity in the scalar float reduction law

Hegel d5c3c738 native/shrinker/floats.rs 102–118 and 164–170,
draws.rs 169–193, state.rs 1326–1338. Integrity and wildcard review
found two projections of negative binary64 maximum. At width 32 it
maps to positive binary32 maximum M without bounds and to the signed
ceiling with a zero ceiling. Recovery review also identified a disjoint
predicate accepting −∞ and +M. That predicate remains outside this law.

At seed 203 and budget 1, fail on magnitude ≥ M. Positive infinity
improves negative infinity and the next probe must use the new sign.
Fail on x ≤ −M instead. The sign flip fails to improve and the negative
probe passes at width 32. The blob is AAEAAAACAAAAAAAA8P8=. Width 64
accepts the probe and reaches AAEAAAACAAAA4P//78c=. Changing a ceiling
from +0 to −0 removes one probe at both widths.

[Law](../../../properties/float_sign.py) checks entry, sign, projection,
acceptance, the final draw and changed-predicate replay calls.
[Mutation](../../../properties/test_float_shrink.py) reuses the original
sign after accepting +∞. Even at width 32 where the callback does not
change, both raw comparison and the independent check reject it.
[First](../../../properties/reports/float-sign.json) and
[fresh](../../../properties/reports/float-sign-fresh.json) measure six
subsets. Only the shared recorder handles transformed generation in the
initial Python frontend. No coordination or concurrent state is involved.
