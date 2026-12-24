# Maintenance

Fortran 2018 with GNU Fortran 14.2.0 on Linux x86-64. Run `make test` here.
Replay uses the system zlib development package (`zlib1g-dev` on Debian).
The compiler must support 128-bit integers and wraparound arithmetic.
The Makefile supplies `-fwrapv` and disables floating-point contraction.

## Callback replay and shrinking

With no output token, `check` returns on the first failing callback.
Pass an allocatable deferred-length character variable as `blob=` to
record choices and get one final confirmation. This requires a
deterministic predicate. The return value remains the original failing
call number. Add `shrink=.false.` for the original tape. The optional
output is unallocated on success. Link `build/recordings.o`,
`build/short_deflate.o` and `-lz` alongside `build/aufheben.o` for custom
programs. The Makefile includes these dependencies.

`replay_case` consumes one flat V1 tape of signed 128-bit integers and
Booleans. It distinguishes a pass, a reproduced failure and invalid
input. On an incompatible draw it supplies a legal fallback to let
the callback finish, then discards that verdict. Avoid side effects.
Bodies up to 1 MiB are supported. Compression is canonical through 8192
bytes, with larger bodies emitted uncompressed.

The callback reducer tries the nearest permitted value to zero and
bisects toward the witness when that fails to preserve the bug. Each
trial must consume the edited choice. It can drop trailing draws and
clamp subsequent values to new bounds, including forced Booleans.
A changed draw type, missing choice, inverted interval or invalid
probability invalidates the trial. Only a failing trial commits the new
prefix. Public replay still requires exact consumption and valid values.
This local search cannot add choices or delete arbitrary interior draws.
It does not reproduce the general reference shrink schedule.

At seed 275 and budget 1, `is_empty` in `tests.f90` draws a count and
that many readings, all in 0 through 10. The original failure
`[3,7,3,3]` shrinks to `[1,0]`. With each reading forced to equal the
count, `batch_limit` reduces `[3,3,3,3]` to `[1,1]` and rejects a saved
`[1,3]`. The native suite also covers negative and positive limits,
dependent bounds, mixed wide choices, malformed input, a changed
predicate, extra and missing choices, and disabling reduction.

With GNU Fortran 14.2, run the following from this directory.

```sh
make test
sed 's/+ rest //' examples/duration.f90 >build/badtime.f90
sed 's/(grams + 99)/grams/' examples/postage.f90 >build/badpost.f90
sed 's/zero_based = slot - 1/zero_based = slot/' examples/batch.f90 >build/badbatch.f90
for name in badtime badpost badbatch; do
  gfortran -std=f2018 -Ibuild build/$name.f90 build/aufheben.o build/recordings.o build/short_deflate.o -lz -o build/$name
  if build/$name; then exit 1; fi
done
if build/badpost AAEAAAAACgEAAAAB; then exit 1; fi
build/postage AAEAAAAACgEAAAAB
```

All three examples passed. All mutations stopped with status 1.
The tray mutation printed `Letters = 1, slot = 1` and the tape
`AXicY2IAAi5GIMEIpQABDgAb`. The
postage mutation printed a one-gram failure. Its saved tape reproduced
the failure and printed `Saved case passed` on the original.

## Running the example

A test receives a mutable case. Each call to a generator advances only
that case. The runner returns zero on success or the first failing callback
number. This example checks a property of two bounded integers.

See [the executable example](examples/example.f90) and [the tests](tests.f90).
For a negative control, the tests require the claim that every number
is zero to fail on the second callback with seed zero and budget 32.
A budget of one draws randomly straight away. Larger budgets start with
the simplest example. Use `tc%boolean()` for a fair coin or
`tc%boolean(0.125d0)` to specify its probability.

## Compare traces

Build with `make`. From `properties/`, run

```sh
python matrix.py --worker fortran ../implementations/fortran/build/worker --out /tmp/fortran-matrix.json
python differential.py --family boolean --family integer --family wide --family weighted --family integer-tails --family integer-seam --family sparse --family exhausted --seed 1465051 --vary-budget --cases 24 --out /tmp/fortran.json --worker ../implementations/fortran/build/worker
```

The [worker](worker.f90) accepts scalar and dependent integer programs
with endpoints from −2¹²⁷ through 2¹²⁷ − 1. It supports Boolean probabilities,
integer divisibility filters, health checks and rejection exhaustion.
The protocol adapter handles generated scalar requests up to 131,071
characters and budgets through 1,000. General failure shrinking, general multi-draw replay,
other compound generators and standalone corpus verification remain open.

## Nested draws

Send one line to `build/worker` to draw a forced true followed by a
nested pair of a fair flag and a flag with probability one quarter.

```json
{"seed":42,"budget":1,"program":{"kind":"tuple","parts":[{"kind":"weighted","p":1.0},{"kind":"tuple","parts":[{"kind":"boolean"},{"kind":"weighted","p":0.25}]}]}}
```

The first flag gets its own forced choice node. It consumes no random
word, so the pair matches the same two draws without the prefix.
The worker supports nonempty tuples of up to 64 Boolean or integer leaves, at
most 32 levels deep, with budgets 1 through 1,000. After the tenth
passing case the scheduler can copy repeated spans of the same shape.

Tuple intervals use signed 128-bit endpoints. Use `type(scalar_product)` for
mixed layouts. A repeated pair of a flag and an integer can be copied
even when its second field uses a different interval. The
[scheduler](NATIVE.md) restores that field to a valid value.

From `properties/`, repeat the 608 matched histories with Bash.

```bash
python report_matrix.py reports/boolean-{stream,copy}-{plain,forced,fair,weighted}.json reports/boolean-block-{flat,grouped,nested}.json reports/mixed-block-{positive,negative,reversed,nested}.json --worker fortran ../implementations/fortran/build/worker --out /tmp/fortran-stream.json
```

## Let the first two draws bound the third

A `dependent_series` generates two integers in the supplied interval,
then a third between them. Each row is one callback. Run [this example](examples/dependent.f90)
with `make build/dependent && build/dependent`.

```fortran
program dependent
  use aufheben
  implicit none
  type(dependent_series) :: draws
  integer(wide) :: row(3)
  integer :: i

  call draws%start(seed=1_wide,budget=32,lo=-100_wide,hi=100_wide)
  do i=1,32
     call draws%next(row)
     if(row(3)<min(row(1),row(2)).or.row(3)>max(row(1),row(2))) &
          error stop 'third draw outside the interval'
  end do
end program
```

Case ten produces `[-13, -35, -17]`. The next case copies the second
parent onto the first. Both parents now equal −35, so the third draw
must also become −35. Change either comparison in the example to reject
equality and even the first case will fail.

To compare these traces from `properties/`, use Bash.

```bash
worker=../implementations/fortran/build/worker
python report_matrix.py reports/{dependent-meetings,whole-word-intervals,cpp-dependent,dependent-compact-before,dependent-edges,dependent-unsigned,dependent-unsigned-holdout}.json --worker fortran "$worker" --out /tmp/fortran-dependent.json
python differential.py --family signed-wide-tail --family integer-seam --cases 48 --vary-budget --seed 1470117 --out /tmp/fortran-tail.json --worker "$worker"
```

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

## Mapped filters

Run the affine_filter.py campaign in properties with this worker. It
checks the callback projection separately from its underlying integer
and counts valid inputs after applying the filter. The fresh batch
matched all 54 requests. Both manual exercises passed and their
documented defects failed. This check covers generation only.

## Changing an integer formula during replay

A filtered scalar replay requires the mapped value and divisor to fit
the wide integer type. Unfiltered integer replay retains its decimal path.

From properties, run projection_replay.py with this worker and
`--subset rejected` to compare an accepted multiple with the same
choice mapped one unit higher. Both manual exercises and their
documented mutations were checked alongside the worker.

## Callback portability

GNU Fortran 14.2 generated stack trampolines for the batch and postage
callbacks and seven test callbacks that captured program state. Keep
callbacks in modules, including those that currently need no state.
The module variables in these serial examples retain the last draw
for diagnostics. They are shared between calls.

Run `make -B test`. The default flags treat trampoline warnings as
errors. On Linux, check `readelf -W -l build/batch` for a GNU_STACK
entry with RW permissions. All ten targets built by the test rule
passed that check. Both manual mutations failed, the repaired postage
case replayed successfully and the broken tray example shrank to
one letter in slot one.

## Integer and affine failure windows

GNU Fortran 14.2 passed `make -B test`. In copies of the two edition 2
examples, removing `+ rest` stopped with `duration failed`. Removing
`+ 99` in postage reduced to one gram. Replaying AAEAAAAACgEAAAAB
stopped with `still fails`, then printed `Saved case passed` after repair.

The worker uses [scalar.f90](scalar.f90) for single integer and affine
failures. Run `python joint_filter.py --worker fortran ../implementations/fortran/build/worker --out /tmp/joint.json`
and repeat with `joint_boundary.py` from properties. Seed 7713 reduces
the raw choice −366 to −96. [Native regression](scalar_tests.f90)
checks the accepted sequence and changed predicate on the recorded choice.
These protocol traces do not extend the public callback reducer.

### Decimal projections

With GNU Fortran 14.2, the test target and both examples above passed
again. The duration mutation failed and the postage mutation reproduced
one gram before the saved case passed after repair. The native scalar
tests now exercise exact cancellation, parity and divisibility beyond
128 bits. From properties run `python projected_release.py --worker
fortran ../implementations/fortran/build/worker --out /tmp/release.json`
and `sh check_joint_mutations.sh`. The latter keeps failure-only omissions
separate from mutations that affect all generation. Scalar shrinking
retains signed 64-bit input bounds. Tuple maps have their own limits.

## Rewriting a typed prefix

With GNU Fortran 14.2.0, `make -B test` passed the native properties,
negative controls, recording checks and edition 2 examples. Omitting
the remainder and dropping the postage bias each stopped with the
expected error. The postage mutant printed one gram, reproduced
from AAEAAAAACgEAAAAB and passed after repair.

From properties run `python typed_slot.py --worker fortran
../implementations/fortran/build/worker --out /tmp/typed.json` and
`sh check_typed_slot.sh`. A separate build with `-O0 -fcheck=all`
matched all 60 typed requests at 1511257 and all 84 flag release
requests at 1510257. At 1508257 it matched 36 of 96 giant-copy requests.
The prefix decoder validates the complete input before drawing.
It accepts flat signed 128-bit integers and Booleans. Products have
at most 64 leaves and depth 32. Tuple failure search remains open.

### Dependent filters and recording prefixes

GNU Fortran 14.2.0, `make -B test`, manual edition 2. The duration
example failed after omitting the remainder. Removing +99 from postage
failed at one gram, failed again with AAEAAAAACgEAAAAB, then passed
after restoring the expression. The native regression includes seed 7
with one valid case after rejection.

From properties run `python dependent_failure.py --seed 0 --worker fortran
../implementations/fortran/build/worker --out /tmp/edge.json`. Five of six
steps match. The worker lacks dependent failure shrinking, including
confirmation and interrupted probes. Generation past the signed 128-bit
limit remains unsupported. At seeds 1515101 and 1515257 each run matched
19/24 steps, including all four replay variants for each triple.

### Observing rejected dependent recordings

Manual edition 2. GNU Fortran 14.2.0 passed `make -B test`, including duration and postage.
Omitting the remainder failed. Removing +99 failed at one gram and again
on AAEAAAAACgEAAAAB. Restoring +99 passed that recording.

From properties run `python dependent_gate.py --seed 0 --worker fortran
../implementations/fortran/build/worker --out /tmp/gate.json`. The worker reports
the rejected callback only with `observe_rejection` enabled. An incomplete
triple or stale final choice remains a replay error. The check covers
completed recordings. F342 search histories remain open.

### Wide list totals

GFortran 14 passed make -B test. Removing the remaining seconds broke duration and truncating postage failed at one gram. AAEAAAAACgEAAAAB reproduced the second defect and passed after repair.

From properties run
`python list_total.py --worker fortran ../implementations/fortran/build/worker --out /tmp/total.json`.
List generation and shrinking remain unsupported.
