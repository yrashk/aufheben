# Maintenance

## Test the recording callback API

With GNAT 14.2 and the zlib development headers, run these commands here.

```sh
./build.sh
build/tests
build/example
build/trays
sh property-check.sh
python3 test_pipe.py
```

[Native callback checks](property_tests.adb) exercise a threshold, disabled shrinking,
a shorter branch, mixed Boolean and integer draws, signed 128-bit endpoints, replay
after repair, malformed and incompatible recordings, and an unstable callback.
[The mutation script](property-check.sh) compiles temporary copies of both
programs and checks the exact counterexamples, exit codes and replay after repair.
From `properties/`, `python -m unittest test_ada_recordings` exercises the shared
decoder on recordings wider than the scalar callback API.

`Hegel.Check` with an `Outcome` stops at the first false return.
`Hegel.Recordings.Check` uses the same callback with a `Run_Result`.
`Cases` counts generated examples and `Probes` counts the additional
confirmations and shrink attempts. Use `Shrink => False` for a single
visit to each generated example. Callback exceptions propagate.
An initial or final confirmation that passes unexpectedly raises
`Unstable_Property`.

The shrinker targets the closest allowed value to zero. It bisects
toward a known failure and repeats sweeps after progress. Re-evaluation
rebuilds each draw's constraints and discards unused choices. A proposal
that needs extra input or violates a later bound is skipped. The only
failure identity is a false return. A smaller input could therefore
break a different check in the same callback. This local search does
not promise a global minimum or the reference engine's shrink history.

The V1 codec supports Boolean and signed 128-bit integer draws in a
recording up to 1 MiB before compression. Replay validates every
declared choice, rechecks the current bounds and saves just the consumed
prefix. Type mismatches and missing draws raise `Invalid_Recording`.
`Passed` on replay means the callback now accepts that particular input.

## Why keep one reading?

Suppose the meter should always read zero. Send this check to the worker.

```sh
build/worker <<'EOF'
{"seed":38,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":true,"fail_at":1}}
EOF
```

The first packet `[3,1,10,4]` contains three readings totaling **15**.
An empty packet passes. Keeping just the first reading still trips the
meter, and changing that reading to zero makes the check pass. The final
`[1,1]` means one reading of **1**.

Change the seed to `275`. This time the readings are **7, 3, 3**.
Look for the two accepted steps. First the meter still trips on **7**
alone, then it still trips when the reducer lowers **7** to **1**.
The two interrupted `[7]` attempts between them treat 7 as a count
without any readings to follow it.

Use `Rule => Total_To_Unit` with `Fail_At => 1` in `Hegel.Counted.Run`.

## Does the count belong in the total?

The saved choices are `[2, 3, 4, 8]`. The first number says to read two
values. Their total is **7**. The trailing 8 belongs to an older check
and drops out of the new recording.

```sh
build/worker <<'EOF'
{"op":"replay","program":{"kind":"counted","lo":0,"hi":8,"fail_at":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":8,"fail_at":7,"fail_through":7,"multiple_of":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
EOF
```

The count check passes because 2 is below 7. The total check fails
at exactly 7. Both return the draws `[2, 3, 4]` and the same shorter
recording. Change `multiple_of` to 2 in the second request. A total
of 7 fails that filter, so the worker returns an error before checking
the failure window.

After `Replay_Counted`, call `Counted_Total (Data)` to add the readings.
Use `Counted_Fails (Data, 7, 7, Multiple_Of => 7, By_Total => True)`
to check the inclusive window. A rejected filter raises `Constraint_Error`.

## Crossing the signed 64-bit boundary

The following interval extends 100 integers on either side of −2⁶³.
With seed 42 the first draw is the endpoint closest to zero. The
second is −2⁶³ − 15, which the worker returns as
`["integer","-9223372036854775823"]` to preserve every digit.

```sh
echo '{"seed":42,"budget":4,"program":{"kind":"integer","lo":["integer","-9223372036854775908"],"hi":-9223372036854775708}}' | build/worker
```

Use `Draw_Integer (TC, -2**63-100, -2**63+100)` in a property.
The native tests also check an 80-bit interval and a narrow interval
at the minimum signed 128-bit value.

## Weighted Booleans

Call `Draw_Boolean (TC, 0.25)` to choose true with probability one
quarter. Omitting the probability requests a fair draw. Both endpoints
are forced and leave the random stream untouched. Interior probabilities,
even the smallest positive binary64 value, consume one word.

The worker matched all 30 ranked weighted histories and all 128
supplemental probes. The latter cover adjacent probabilities across the
decision boundary, forced endpoints and agreement with a fair Boolean.

## Nested Boolean tuples

With seed 3 and budget one, the first two fair draws are false and true.
The forced endpoints between them add choices without advancing the stream.
Run this example from the implementation directory.

```sh
build/worker <<'JSON'
{"seed":3,"budget":1,"program":{"kind":"tuple","parts":[{"kind":"boolean"},{"kind":"tuple","parts":[{"kind":"weighted","p":1.0},{"kind":"weighted","p":0.0},{"kind":"boolean"}]}]}}
JSON
```

The callback receives `[false, [true, false, true]]`. Its four choice nodes
appear in draw order. The worker matched 192 supplemental histories
across plain, forced, fair and weighted insertions. Tuple generation
supports Boolean and bounded integer leaves and nesting depth up to 32.

### Copying repeated tuples

After ten callbacks the runner can copy choices between matching spans.
The [native regression](tests.adb) uses the layout `[[?,?],[?,?]]`
and probabilities 0.5, 0, 0.5 and 1. The first flags have equal
probabilities, so the two pairs can be copied. The second flags are
forced at their destinations. With seed 0 and budget 16 the last
callback receives `[[true, false], [true, true]]`.

The worker matched 192 copy histories and 96 repeated-block histories,
plus 72 fresh block histories at seed 1466002. These include budgets
through 32. The copy scheduler supports fixed tuples.

### Mixed integer and Boolean tuples

Use `?` for a Boolean and `#` for a bounded integer. The native test
uses `[[?,[#,?]],[?,[#,?]]]` with fair flags and intervals 33…36 and
−68…−65. At seed 1467011 the tenth callback yields
`[[false,[35,true]],[true,[-67,false]]]`. Copying the left block into
the right produces `[[false,[35,true]],[false,[-66,true]]]`. The
copied 35 falls outside the destination interval, so it becomes −66,
one step from the closest endpoint to zero.

## Replay beyond the compiler’s integer range

The example above uses Ada’s `Big_Integer` type. In GNAT 14 even that
type has a limit. For a sensor whose readings can exceed 6,432 bits,
use `Replay_Decimal` with signed decimal bounds. Its `Value` is an
unbounded string. Use `Less` to compare two readings in numeric order.

After building the worker, run the [regression](../../properties/test_ada_recordings.py)
from `properties/` with `python -m unittest test_ada_recordings`. It replays
both signs across the limit and finishes with zero in the same worker.

## Keep the worker open between requests

Run `python3 test_pipe.py` after building. The test pads a replay request
to several widths and reads each reply before sending the next line.
At 2,000 characters the old reader waited for another request. A test
that closed the input after every example missed the problem.

## Build and check

Tested with GNAT 14.2.0 on x86-64 Linux. Install the system zlib development
package for replay (on Debian, `zlib1g-dev`). From this directory run

```sh
./build.sh
build/example
build/tests
```

The tests check deterministic draws, a budget of one, singleton entropy,
the eleventh dependent callback from F221, a 512-case range property and
an intentionally false Boolean property.

The JSON-lines worker at `build/worker` accepts Boolean, integer, divisibility
filter and dependent triple generation programs. It emits the callback
history including choice constraints and supports lossless tagged numbers.
A fresh comparison from the repository's properties directory
matched 204 histories with hegeltest 0.6.1 and libhegel 0.53.8.

```bash
args=()
for family in boolean integer wide dependent sparse exhausted integer-edges dependent-edges unsigned64 integer-tails dependent-unsigned integer-landmarks dependent-span integer-upper-seam integer-int63 dependent-compact dependent-pool; do
    args+=(--family "$family")
done
python differential.py "${args[@]}" --cases 12 --seed 1452901 --vary-budget --out /tmp/ada-fresh.json --worker ../implementations/ada/build/worker
```

See [implementation notes](NATIVE.md) for coverage limits.

## Mapped filters

Run the affine_filter.py campaign in properties with this worker. It
checks the callback projection separately from its underlying integer
and counts valid inputs after applying the filter. The fresh batch
matched all 54 requests. Both manual exercises passed and their
documented defects failed. This check covers generation only.

## Changing an integer formula during replay

Scalar replay checks divisibility on the projected big integer.
The event retains the original integer choice.

From properties, run projection_replay.py with this worker and
`--subset rejected` to compare an accepted multiple with the same
choice mapped one unit higher. Both manual exercises and their
documented mutations were checked alongside the worker.

## Scalar failure windows

GNAT 14.2 on Linux passed the commands above, including both manual
exercises. The mirror mutation failed at −1 and omitting the five extra
units failed with one item. Replaying AAEAAAAACgEAAAAB failed before
the repair and passed afterwards. The invalid recording was rejected.

Run `build/tests` for the accepted sequence 47 → 15 → 7 → 5 and
the single-choice encoding. From properties run `python -m unittest
test_ada_recordings` for the 6,432-bit boundary regression. A filter
used to force even plain decimal replay through GNAT's limited integer
conversion. Replay now reduces the digits modulo the divisor and tests
the final digit for parity. Divisors, intermediate remainders and affine
arithmetic still need to fit GNAT big integers. Generation needs raw
bounds in Number. The worker does not support weighted integer windows
or explicit shrink targets.

## Replay through forced fields

With GNAT 14.2.0, reran the commands under Test the recording callback
API. Both edition 2 examples passed. Single negation failed at −1 and
truncating the tray count failed at one. The tray recording reproduced
the failure and passed after repair. The mutation script now also runs
the callback regressions in property_tests.adb, including a forced flag
over an integer, a following ordinary integer, and a missing forced tail.

From properties run
`python inner_prefix.py --worker ada ../implementations/ada/build/worker --out /tmp/inner.json`
and `sh check_inner_mutations.sh`. The worker uses the public Replay
callback for tuples. Its source values must fit signed 128 bits, even
when a later map would cancel a larger input. Tuple failure search
remains open. The raw recording parser still validates the whole envelope.

## Dependent rejection and health checks

GNAT 14.2 passed the recording callback commands above. Example and
Trays passed. Removing the second negation failed at −1. Dropping the
rounding term failed at one item. The latter recording failed again
before repair and passed afterwards. The pipe and long scalar recording
tests passed. Tests.adb also runs the function overload with a rejected
first case, 50 and 459 consecutive rejections, and one valid case
before exhaustion at 560 calls.

In properties run
`python dependent_health.py --worker ada ../implementations/ada/build/worker --seed 1514101 --out /tmp/health.json`.
Repeat with 1514257 and 0. All 52 requests matched.
The dependent-switch histories matched 96 of 121 including all
70 replays. Generation still needs signed 128-bit bounds. General
dependent shrinking and arbitrary filtered callback shapes remain open.

### Observing rejected dependent recordings

Manual edition 2. GNAT 14.2.0 passed `sh build.sh`, `build/tests`, example and trays.
Single negation failed at −1. Removing +5 failed at one pastry and
failed again on AAEAAAAACgEAAAAB. Restoring +5 passed that recording.

From properties run `python dependent_gate.py --seed 0 --worker ada
../implementations/ada/build/worker --out /tmp/gate.json`. The worker reports
the rejected callback only with `observe_rejection` enabled. An incomplete
triple or stale final choice remains a replay error. The check covers
completed recordings. F342 search histories remain open.

### Wide list totals

GNAT 14 passed build.sh, build/tests, example and trays. Single negation failed at −1 and dropping +5 failed at one item. AAEAAAAACgEAAAAB reproduced the second defect and passed after repair.

From properties run
`python list_total.py --worker ada ../implementations/ada/build/worker --out /tmp/total.json`.
List generation and shrinking remain unsupported.
