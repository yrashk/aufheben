# Maintenance

This from-scratch implementation uses Object Pascal records for the runner
and each independently seeded case. Pass a property to `Check` to run it
until the first false result or until the case budget runs out.

## Callback failures and individual replay

The three-argument `Check` keeps its original first-failure behavior.
Pass a `TFailure` as a fourth argument for the one-based generation index
and a V1 choice blob. This form requires a deterministic callback because
it repeats the failed input before returning. The optional fifth argument
disables shrinking when set to `False`. Neither entry point intercepts
exceptions raised by the property.

`Replay` calls the property once, checking each type and bound, including
forced Boolean values and bounds computed from preceding draws. It
accepts a changed predicate and returns its current verdict. It rejects
unused or missing draws. The codec accepts flat Boolean and signed
128-bit integer choices, including unsigned 64-bit draws, up to a 1 MiB
unpacked body. Bodies over 8192 bytes use the uncompressed envelope.

The callback reducer tries the permitted value closest to zero and
bisects back toward the witness if needed. A failing trial that consumes
the changed draw can discard an unused suffix. Each retained draw must
still fit its current type and bounds. An empty dependent interval or a
request for an extra draw rules out that trial. The reducer revisits
earlier positions after simplifying later ones because a smaller item
can make a shorter count legal. Public replay always checks the entire
recording. This local search cannot delete arbitrary interior choices,
explore all nonmonotone predicates or reproduce the full reference
search schedule.

With Free Pascal 3.2.2, run the following from this directory.

```sh
./build.sh
build/tests
build/balance
build/boxes
sed 's/-(-Amount)/-Amount/' examples/balance.pas >build/balbug.pas
sed 's/(Eggs + 11)/Eggs/' examples/boxes.pas >build/boxbug.pas
fpc -FEbuild -FUbuild build/balbug.pas
fpc -FEbuild -FUbuild build/boxbug.pas
build/balbug || test "$?" = 1
build/boxbug || test "$?" = 1
build/boxbug AAEAAAAACgEAAAAB || test "$?" = 1
build/boxes AAEAAAAACgEAAAAB
```

Both originals passed. The mutations exited with status 1. The faulty
packing code printed `Eggs = 1`. Its saved token failed on the mutation
and printed `Saved case passed` on the original. Native regressions cover
mixed choices, dependent bounds, negative thresholds, a changed predicate,
incompatible shapes, a truncated recording and disabling reduction.

At seed 275 with one trial, the nonempty basket failure reduces from
`[3,7,3,3]` to `[1,0]`. Requiring a positive sum instead gives `[1,1]`.
The tests also exercise an empty basket, retry after a bound changes,
an incompatible fixed reading and strict rejection of leftover choices
on both passing and failing replays.

## Reproduce the sampling checks

The first varied-budget run found two errors in large negative draws.
At seed 16633418754874828672 and budget three, the last result was
−4742195031299788. The reference returns −4742195031299787. Adding one
half to an already integral binary64 value rounded it to its even neighbor.
A second reduced program exposed a difference of one in the exponential
tail. Both cases now have native regression checks.

Using hegeltest 0.6.1 with libhegel 0.53.8, the rerun matched 204 fresh
histories. Run the comparison from the properties directory.

```bash
args=()
for family in boolean integer wide dependent sparse exhausted integer-edges dependent-edges unsigned64 integer-tails dependent-unsigned integer-landmarks dependent-span integer-upper-seam integer-int63 dependent-compact dependent-pool; do
    args+=(--family "$family")
done
python differential.py "${args[@]}" --cases 12 --seed 1452902 --vary-budget --out /tmp/pascal-fresh.json --worker ../implementations/pascal/build/worker
```

See [implementation notes](NATIVE.md) for remaining limitations.

## Crossing the signed 64-bit boundary

The following interval extends 100 integers on either side of −2⁶³.
With seed 42 the first draw is the endpoint closest to zero. The
second is −2⁶³ − 15, which the worker returns as
`["integer","-9223372036854775823"]` to preserve every digit.

```sh
echo '{"seed":42,"budget":4,"program":{"kind":"integer","lo":["integer","-9223372036854775908"],"hi":-9223372036854775708}}' | build/worker
```

Import `WideInts` and use `TC.DrawWide` in a property. For example,

```pascal
X := TC.DrawWide(TWide.Parse('-9223372036854775908'),
                 TWide.Parse('-9223372036854775708'));
```

The native tests also check an 80-bit interval and a narrow interval
at the minimum signed 128-bit value.

## Weighted Booleans

Call `TC.DrawBoolean(0.25)` to choose true with probability one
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
The [native regression](tests.pas) uses the layout `[[?,?],[?,?]]`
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

## Which readings enter the total?

A packet holds `[2, 1, 33, 66]`. The first number requests two readings.
The meter therefore reports **1 + 33 = 34**. The spare 66 stays unread.
Run this after building the worker to move the alarm threshold by one.

```sh
for floor in 34 35; do
  printf '{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":66,"sized":true,"multiple_of":17,"fail_at":%s},"blob":"AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw=="}\n' "$floor" |
    build/worker | grep -o '"verdict":"[a-z]*"'
done
```

Expect `fail` at 34 and `pass` at 35. Both runs admit the total because
34 is divisible by 17. Change the divisor to 3 and remove the `grep`
pipeline to see the rejection error.

## Can the same packet trip the alarm?

Set an alarm at 13 and give each reading a limit of 10. Then share
the same limit across the whole packet. Use the same seed both times.

```sh
for shared in false true; do
  printf '{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":%s,"fail_at":13,"shrink":false}}\n' "$shared" |
    build/worker | grep -o '"draws":\[[0-9,]*\]\|"status":"[a-z]*"' | awk '!seen[$0]++'
done
```

The first run fails with `[3,7,3,3]`. The readings sum to exactly 13.
With the shared limit each of three readings can reach at most 3.
This time `[3,2,1,1]` passes. Set `shrink` to `false` explicitly to
keep the first failure unchanged.

## What if an empty packet fails?

Lower the alarm threshold to zero. The same readings still fail, but
so does a packet with no readings. Ask the runner to shrink it.

```sh
printf '%s\n' '{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":0,"shrink":true}}' |
  build/worker | grep -o '"draws":\[[0-9,]*\]' | sed -n '1p;$p'
```

The first draw is `[3,7,3,3]`. The last is `[0]`, the count alone.
Its total is zero.

## Which reading keeps the alarm on?

Raise the threshold to one. This time the empty packet passes.
Look for the first shorter packet that still fails.

```sh
printf '%s\n' '{"seed":38,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":1,"shrink":true}}' |
  build/worker | sed 's/^.*"trace":\[//' | grep -o '"draws":\[[0-9,]*\]' | awk '!seen[$0]++' | head -4
```

The runner starts from `[3,1,10,4]`. It tries `[0]`, keeps `[1,1]`,
then tries `[1,0]`. The last attempt passes. The smallest failure is
one reading of one.

Change the seed to `275` and replace `awk` and `head` with
`sed -n '7,12p'` to see the first six shrink attempts. From
`[3,7,3,3]`, the runner keeps `[1,7]`. The packet `[1,0]` passes.
It tries seven twice as a count, but neither attempt supplies any
readings. Both stop with `interrupted`. Lowering the reading to one
gives the same smallest failure, `[1,1]`. A failing packet whose first
reading is zero still falls outside this search.

## Build and check

Tested with Free Pascal 3.2.2 on x86-64 Linux, including RTL, FCL JSON, FCL Base
and paszlib. From this directory run

```sh
./build.sh
build/example
build/tests
```

The tests check deterministic draws, budget one, singleton entropy, a
512-case range property and an intentionally false Boolean property.
The JSON-lines worker at `build/worker` supports Boolean and bounded
integer generation, filters and dependent triples.

## Mapped filters

Run the affine_filter.py campaign in properties with this worker. It
checks the callback projection separately from its underlying integer
and counts valid inputs after applying the filter. The fresh batch
matched all 54 requests. Both manual exercises passed and their
documented defects failed. This check covers generation only.

## Changing an integer formula during replay

Scalar replay uses signed 128-bit arithmetic for the mapped value and
divisibility test. The choice retains the integer before mapping.

From properties, run projection_replay.py with this worker and
`--subset rejected` to compare an accepted multiple with the same
choice mapped one unit higher. Both manual exercises and their
documented mutations were checked alongside the worker.

## Projected failures

Free Pascal 3.2.2 with FCL and Base passed `sh build.sh`, `build/tests`,
`build/balance` and `build/boxes`. Replacing double negation by single
negation exited 1. Removing the rounding term failed at one egg and
`build/boxes AAEAAAAACgEAAAAB` reproduced it. The restored example passed
on the same input. CheckScalarWindow tests the reflected reduction,
a repaired predicate and the signed 64-bit multiplication boundary.
From properties run
`python residue_wide.py --worker pascal ../implementations/pascal/build/worker --out /tmp/wide.json`.
The worker handles wider results than its signed affine operands.
Its scalar schedule does not generalize to arbitrary callback programs.

## Decimal maps and filter termination

Free Pascal 3.2.2 passed the build, native tests, balance and boxes
commands above. Single negation and removing +11 both exited 1.
The latter reproduced at one egg with AAEAAAAACgEAAAAB and the repair
passed the saved case. CheckDecimalMaps compares 8,625 small signed
projections against integer arithmetic and checks long multiples,
opposite signs and exact cancellation.

From properties use `python projected_health.py --worker pascal
../implementations/pascal/build/worker --out /tmp/pascal-health.json`.
The scalar worker now handles decimal coefficients and divisors beyond
128 bits. The raw failure search still requires a signed or unsigned
64-bit interval. The tuple and counted workers have separate arithmetic
limits. The public callback scheduler is unchanged.

## Product bounds and changed Boolean probabilities

Free Pascal 3.2.2 passed `sh build.sh`, `build/tests`, `build/balance`
and `build/boxes`. For edition 2, removing the second negation and
dropping the packing bias each exited 1. The packing mutant reported
one egg and reproduced it from AAEAAAAACgEAAAAB. Restoring the bias
printed Saved case passed for that recording.

CheckPrefix exercises the public ReplayPrefix callback with a forced
overwrite, a missing forced tail, an ordinary missing draw, an unused
suffix and a changed predicate. CheckWideProduct checks calls ten and
eleven at seed 42 above 2⁶⁴. From properties run
`python flag_release.py --worker pascal ../implementations/pascal/build/worker --out /tmp/flags.json`
and `sh check_flag_release.sh`. The strict Replay entry point retains
its earlier unused-choice checks. Prefix replay still decodes the full
input first. Raw callback draws use signed 128-bit words and flat
Boolean or integer records. Arbitrary-width raw choices remain open.

## Dependent rejection and health checks

Free Pascal 3.2.2 passed the callback commands above. Balance and
Boxes passed. Removing the second negation and dropping the rounding
term both exited with status 1. The latter failed with one egg and
its recording passed after repair. The native tests passed.

In properties run
`python dependent_health.py --worker pascal ../implementations/pascal/build/worker --seed 1514101 --out /tmp/health.json`.
Repeat with 1514257 and 0. All 52 requests matched.
The dependent-switch histories matched 96 of 121 including all
70 replays. TWide now covers the negative side of the signed 64-bit
limit too. Generation remains limited to signed 128-bit bounds.
General dependent shrinking and filtering through arbitrary public
callbacks remain open.

### Observing rejected dependent recordings

Manual edition 2. Free Pascal 3.2.2 passed `sh build.sh`, `build/tests`, balance and boxes.
Single negation failed. Removing +11 failed at one egg and again on
AAEAAAAACgEAAAAB. Restoring +11 passed that recording.

From properties run `python dependent_gate.py --seed 0 --worker pascal
../implementations/pascal/build/worker --out /tmp/gate.json`. The worker reports
the rejected callback only with `observe_rejection` enabled. An incomplete
triple or stale final choice remains a replay error. The check covers
completed recordings. F342 search histories remain open.

### Wide list totals

Free Pascal 3.2.2 passed build.sh, build/tests, balance and boxes. Single negation failed and dropping +11 failed at one egg. AAEAAAAACgEAAAAB reproduced the second defect and passed after repair.

From properties run
`python list_total.py --worker pascal ../implementations/pascal/build/worker --out /tmp/total.json`.
Elements remain signed 64-bit. Decimal accumulation avoids overflow on cancelling prefixes.

### F351 and F352 generation

Free Pascal 3.2.2 passed `sh build.sh`, `build/tests`, `build/balance`
and `build/boxes`. Single negation failed. Dropping +11 failed at one egg
and failed again with AAEAAAAACgEAAAAB. The restored boxes program passed
that recording. The native regression checks the copied flag and fresh
repeat separately, and changes the returned row to test cache ownership.

From properties run the following after the build.

```sh
TOTAL_PASCAL=../implementations/pascal/build/worker python -m unittest test_list_total
sh check_list_copy.sh
python differential.py --replay-all reports/pascal-list-random.json --worker ../implementations/pascal/build/worker
```

The 640 generation requests matched across five families at seed 1528337.
Both mutations lost four of ten boundary checks. Generation with a failure
window remains outside the supported list subset. No shrink result follows
from the generation matches.
