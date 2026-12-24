# F507–508 · Scalar float shrinking

High priority safety and reachability. Hegel d5c3c738 libhegel/src/native
core/float_index.rs 5–100, core/choices.rs 685–728 and 815–897,
shrinker/floats.rs 82–111 and 240–329, shrinker/mutation.rs 46–98.
The [law](../../../properties/float_shrink.py) checks windows on callback
values, five confirmations, accepted raw choices, final replay bytes and
the failure that disappears under a new predicate.

* F507 inclusive, interior, negative, threshold and zeros vary signs,
  windows and budgets. Require ten ascending powers for interior.
  Replay and repair use AAEAAAACAAAAAAAA8D8= with one predicate edit.
* F508 collision and relax use binary32 at exponents 24–35. Require
  distinct raw trials and both decisions for the same failing draw.

## Investigation log

Recovery isolated the inclusive and interior searches at seed 0.
Integrity reduced the decision collision to 2²⁴ and two successors.
The wildcard review separated sign-bit failure from strict negativity.
[Tests](../../../properties/test_float_shrink.py) check the latter via
pinned callbacks and kill merged attempts and decision mutations.
[First](../../../properties/reports/float-shrink.json) and
[fresh](../../../properties/reports/float-shrink-fresh.json) histories
are sequential. Some threshold cases never fail. These checks do not
cover multiple choices, concurrency or nonfinite shrinking.
