# Native Hegel subset for Lean

**Native adaptation.** This frontend retains upstream code and runs on a local engine.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

Lean 4.37.1 and Lake, tested on Linux x86-64 with zlib development headers.
The generator, random streams, mutation, shrinking, replay, reporting and
worker are written in Lean. The C adapter only passes buffers to zlib.
No Rust engine or reference package is needed to build or run the library.

```lean
import Hegel
open Hegel Hegel.Property

def small : Property Unit := do
  let n ← forAll (Gen.int 0 100)
  assertThat (n < 12) "threshold"

def main : IO Unit := do
  let r ← check "small" small {seed := some 7, maxExamples := 100}
  if let some failure := r.failures[0]? then
    let evidence ← replay failure.blob small
    IO.println (reprStr evidence.annotations)
```

## Checks

```bash
lake test
lake build checker
.lake/build/bin/checker ../../fixtures/*.json ../../fixtures/oracle/*.json
cd ../../properties
w=../implementations/lean/.lake/build/bin/checker
python recheck.py reports/lean-{scalars,seam,wide-failures,counted-before,counted,sized}.json --replay --worker "$w"
python recheck.py reports/{swift-scalars,odin-scalars-before,haskell-scalars-third,bounded-integral-before,odin-affine-before,odin-affine-mapped}.json --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
python differential.py --control --family integer --cases 16 --seed 372099174 --out /tmp/control.json --worker "$w"
```

The checker reads JSON lines without file arguments. Frozen verification
matched 462 runs, 15,515 callbacks and 134 actual failure replays, skipping
277 unsupported runs. The six Lean reports matched 2,560 generated cases,
one reduction and 464 independent replays. Historical reports matched on 4,928 generated and
five reduced cases. The prefix campaign covers 64 raw, compressed and
malformed inputs. The last command deliberately perturbs results and
detected nine differences. The [campaign notes](../../properties/README.md)
give fresh seeds and the [findings](https://yrashk.com/aufheben/findings.html) cover F90–F93.

The native tests exercise registered properties, replay tokens, 32 nested
threshold searches with changed predicates, 64 wide signed tape round trips,
health checks, rejected inputs, reflection, zero probes, dynamic bounds
and the difference between mutation and explicit replay.

## Scope

The target is the portable 0.53.8 behavior. The original frontend pins
0.43.1. Supported paths include arbitrary-precision bounded integers,
probability-weighted Booleans, affine maps, dependent integer draws,
scalar tuples, counted sequences,
assumptions, scalar reduction and counted integer reduction. Replay limits include 16 MiB of
raw data, 2^20 choices and 65,536 bytes per integer.

General multi-choice shrinking, arbitrary span labels, mixed-group
mutations, rich recursive generators, float and text choices, databases,
multiple failures and target search remain open. Variable-size collections
and the settings and reporting surfaces are partial. Some settings are
rejected and some fields are metadata only. Derandomization without a
seed uses zero. The generator span wrapper currently runs its body directly.

## Attribution

Adapted the generator, arbitrary instances, settings, property and test APIs
from [Alok Singh's MIT-licensed binding](https://github.com/alok/hegel-lean/tree/541e32b510be1ac99050ac752e857ca4d4d4c59b).
Hegel/Replay.lean, Hegel/Diff.lean, Hegel/Report/Types.lean and both files
in Tests/ are preserved from that revision. See [LICENSE](LICENSE),
[Hegel's notice](LICENSE.hegel) and the [expm1 notice](LICENSE.expm1).

### Counted sequences

`Gen.countedIntegers hi sized` draws a length followed by that many
integers. With `sized`, the element bound is the upper count divided by
the positive length, rounded down. The reducer targets count predicates
with positive minima through ten and empty minima tested through an
upper count of 32. An explicit replay never fills missing choices.
Short dynamic DEFLATE blocks (48–128 bytes before compression) follow
[miniz_oxide 0.8.9](LICENSE.miniz). Other lengths use zlib.

### Dependent integer draws

Two `Gen.int` draws set the bounds for a third. The runner picks a pair
of spans before checking their intervals. Copying one endpoint over the
other can leave just one legal third value. The [native test](Tests.lean)
checks callbacks 10 and 11 of [F141](https://yrashk.com/aufheben/findings.html#F141).
It also verifies that replay rejects the tape `[0, 0, 1]` since the last
value must be zero. This covers generation and strict replay. General
shrinking for dependent predicates remains open.

From `properties/` with the pinned oracle and the checker built, run

```bash
w=../implementations/lean/.lake/build/bin/checker
python recheck.py reports/dependent-compact-before.json --worker "$w"
python differential.py --family dependent --family dependent-edges \
  --family dependent-unsigned --family dependent-span --family dependent-compact \
  --cases 40 --vary-budget --seed 981337120 --out /tmp/lean-dep151.json --worker "$w"
```

The fresh campaign matched 200 generated inputs. The regression report
matched all 24 generated cases and one reduced witness.
