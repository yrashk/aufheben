# Free Pascal

## Undo a sign change

Pass a function pointer to the runner. Each call draws a bounded integer and
checks that negating it twice returns the starting value.

Run [the example](example.pas) from this directory with
`./build.sh && build/example`.

[Build and check](#build-and-check)

```pascal
program Example;
{$mode objfpc}
uses Hegel;

function ReverseSignTwice(var TC: TCase): Boolean;
var
  X: Int64;
begin
  X := TC.DrawInteger(-100, 100);
  Result := -(-X) = X;
end;

begin
  if not Check(42, 100, @ReverseSignTwice) then Halt(1);
  WriteLn('Passed');
end.
```

### What to expect

The example prints `Passed`. Change the expression to `-X = X` and the first
nonzero draw makes the program exit with code 1.

---

This from-scratch implementation uses Object Pascal records for the runner
and each independently seeded case. Pass a property to `Check` to run it
until the first false result or until the case budget runs out.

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

## Replay a reading after changing the alarm threshold

A sensor recorded −129. The alarm used to sound below −100. Would that
same reading still trigger it below −150? Open [replay.pas](replay.pas)
or run `build/replay` after building the examples.

```pascal
program Replay;
{$mode objfpc}{$H+}
uses IntegerTapes;

var
  Reading: TRecordedInteger;
begin
  Reading := ReplayInteger('AXicY2QAAi4mIFH/HwACZwGM', '-200', '200');
  WriteLn(Reading.Value);
  WriteLn(CompareInteger(Reading.Value, '-100') < 0);
  WriteLn(CompareInteger(Reading.Value, '-150') < 0);
end.
```

You should see `-129`, `TRUE`, then `FALSE`. Only the alarm rule changed.
Now change the lower bound in `ReplayInteger` from `'-200'` to `'-128'`.
The recording falls outside the sensor’s legal range, so the call raises
`ERecording` before either rule runs.

Bounds and readings use decimal strings so you can replay values beyond
the compiler’s integer range. Use `CompareInteger` for numeric order.
The returned `Blob` holds just the consumed choice, ready for another run.

## What happens when the count changes?

A meter can take up to six readings at a time. Each reading is an
integer between zero and six. Check both limits in [samples.pas](samples.pas)
with `./build.sh && build/samples`.

```pascal
program Samples;
{$mode objfpc}
uses Hegel;

var
  Meter: TCountedSeries;
  Readings: TReadings;
  Accepted: Boolean;
  I, J: Integer;
begin
  Meter.Init(0, 12, 6, False);
  for I := 1 to 12 do begin
    Meter.Next(Readings, Accepted);
    if not Accepted or (Length(Readings) > 6) then Halt(1);
    if I >= 10 then Write(Length(Readings), ' readings =');
    for J := 0 to High(Readings) do begin
      if Readings[J] > 6 then Halt(1);
      if I >= 10 then Write(' ', Readings[J]);
    end;
    if I >= 10 then WriteLn;
  end;
end.
```

The last three calls show why the first draw matters.

```text
3 readings = 2 5 6
6 readings = 2 5 6 4 2 6
2 readings = 2 5
```

On call ten the count is three. The generator copies the final six
into the count slot and draws three more readings. Next it returns
to the original sample, copies the two and keeps only two readings.
The count itself stays outside the array.

Change the fourth argument to `True` to share six units across
the readings. A sample of three now allows at most two per reading.

To request even counts, use `Meter.Init(0, 13, 6, True, 2)`.
The [native test](tests.pas) shows how to process the filter.
Count only accepted samples toward the budget. At seed zero the
first 18 calls yield 13 accepted samples and five rejections.

### Can the failure survive an empty sample?

Suppose a meter needs at least 15 readings. The [native test](tests.pas)
asks for a single random sample at seed zero. It gets 14. Try the
reduction with `./build.sh && build/tests`.

```pascal
var
  Series: TCountedSeries;
  Steps: TCountedHistory;
  Values: TReadings;
  Accepted: Boolean;
begin
  Series.Init(0, 1, 17, True);
  Series.Next(Values, Accepted);
  if Accepted and (Length(Values) <= 14) then
    Steps := Series.ReduceToEmpty(14);
end.
```

Two changes survive. First, the eight readings equal to one become
zeros. Then the count drops to zero. The final recording
`AAEAAAAACgEAAAAA` holds that count alone.

Look for an interrupted attempt with a count of 17. The reducer can
generate only 16 extra readings per attempt. The missing reading keeps
the predicate from running.

### What if an empty sample passes?

Suppose the meter should stay silent. Any sample with one to six
readings fails. Reuse the declarations from the previous example and
try the [second reduction](tests.pas) with seed one.

```pascal
Series.Init(1, 12, 6, False);
Series.Next(Values, Accepted);
Series.Next(Values, Accepted);
Steps := Series.ReduceWindow(1, 6);
```

The first call returns an empty sample. The second returns
`[5, 6, 5]`. Keeping just the first reading still exposes the problem.
The smallest failure is a single reading of zero. Its recording
`AAIAAAAACgEAAAABAAoBAAAAAA==` contains two choices, the count
`1` and the reading `0`. Replay it with a failure threshold of two
and the sample passes.

### What if the meter reads in pairs?

Keep the same failure rule, but accept only even counts. Reuse the
declarations above and follow the [filtered test](tests.pas).

```pascal
Series.Init(0, 12, 6, True, 2);
Series.Next(Values, Accepted);
Series.Next(Values, Accepted);
Series.Next(Values, Accepted);
Steps := Series.ReduceWindow(1, 6);
```

At seed zero the empty sample passes. The next sample has five
readings and the filter rejects it. The third has two readings,
`[2, 0]`, and fails. A single reading cannot survive the filter.
The smallest failure is `[0, 0]`. Its recording
`AXicY2YAAi5GIMEEoaA8BgACLAAn` starts with the count two.

Change the failure rule to exactly one reading and no accepted sample
can fail. The worker still records rejected samples and checks whether
the filter discards too many.

### What if exactly three readings cause a failure?

A meter freezes only when it sends a batch of three. Dropping a
reading makes the problem disappear. Use the declarations above and
set both failure bounds to three, as in the [native test](tests.pas).

```pascal
Series.Init(1, 32, 6, False);
Series.Next(Values, Accepted);
Series.Next(Values, Accepted);
Steps := Series.ReduceWindow(3, 3);
```

The first sample is empty. The second has three readings. Watch
the two equal values change together.

| Step | Readings |
| --- | --- |
| Initial failure | `[5, 6, 5]` |
| Replace both fives | `[0, 6, 0]` |
| Replace the six | `[0, 0, 0]` |

The smallest failing sample still contains three readings. Replay
`AXicY2EAAi5GIMEMoRhQKQADtAA0` to get the count three followed by
three zeros.

## How many readings fit?

A meter saved four numbers, `2, 1, 33, 66`. The first number says how
many readings follow. That makes 1 and 33 the readings. The last
number belongs to the next sample.

Save this as `count.pas` beside [IntegerTapes](integertapes.pas).
After `./build.sh`, run `fpc -FEbuild -FUbuild count.pas` and
`build/count`.

```pascal
program Count;
{$mode objfpc}{$H+}
uses IntegerTapes;
const
  Saved = 'AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw==';
var
  Tape: TRecordedList;
  Limit: Int64;
  I: Integer;
begin
  Tape := ReplayCounted(Saved, 0, 66, True, Limit);
  WriteLn('Count = ', Tape.Values[0]);
  Write('Readings =');
  for I := 1 to High(Tape.Values) do Write(' ', Tape.Values[I]);
  WriteLn;
  WriteLn('Limit per reading = ', Limit);
end.
```

Expect these three lines.

```text
Count = 2
Readings = 1 33
Limit per reading = 33
```

Sharing a maximum of 66 between two readings gives each a limit of
33. Lower the maximum to 65 and each can reach only 32. The call
raises `ERecording`. Change the fourth argument to `False` to give
each reading its own limit of 65. Both fit again. The returned
`Tape.Blob` keeps only the count and its two readings.

## Read only the first two prices

A receipt records three prices in cents, 7, 128 and 255. The new rule
checks just the first two and rejects prices over 128. Can we reuse the
receipt? Save this program as `prices.pas` beside [IntegerTapes](integertapes.pas).

```pascal
program Prices;
{$mode objfpc}{$H+}
uses IntegerTapes, SysUtils;
var
  Receipt: TRecordedList;
begin
  Receipt := ReplayIntegers('AXicY2YAAi5GIMHOwMUEpBoYIPR/BgAJ1gGt', '0', '128', 2);
  WriteLn(StrToInt(Receipt.Values[0]) + StrToInt(Receipt.Values[1]));
  WriteLn(Receipt.Blob);
end.
```

Run `fpc -FEbuild -FUbuild prices.pas` after `./build.sh`, then run
`build/prices`. The total is `135`. The returned recording
`AAIAAAAACgEAAAAHAAoCAAAAgAA=` contains just the two prices.
The third field must be well formed, but its price is outside the part
we read. Change the final argument to `3` and the new limit applies
to 255 as well. That raises `ERecording`.

## Read past a stop marker

A recording contains two readings, −5 and 4, each preceded by a stop
marker. A property that requires one reading must ignore the first stop.
If it requires two readings, it must ignore both. Keep the maximum at
three so the final stop is still a choice.

Save this program as `readstops.pas` in this directory.

```pascal
program ReadStops;
{$mode objfpc}{$H+}
uses IntegerTapes;
const Saved = 'AAUAAAABAAAKAQAAAPsBAAAKAQAAAAQBAA==';
var
  Readings: TRecordedList;
  Minimum: Integer;
begin
  for Minimum := 0 to 2 do begin
    Readings := ReplayIntegerList(Saved, '-9', '9', Minimum, 3);
    WriteLn(Length(Readings.Values), ' readings, saved as ', Readings.Blob);
  end;
end.
```

After `./build.sh`, run `fpc -FEbuild -FUbuild readstops.pas` and
`build/readstops`. The three lines report 0, 1 and 2 readings. Compare
their recordings. Each contains just the readings consumed and the
decisions that led to them. A fixed-length recording uses no markers.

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

## Why two identical tuples can be different tests

Run the worker with four integers between −8 and 8. The third field
multiplies its input by zero and adds 100. Can you tell when it receives
a different input?

```sh
build/worker <<'JSON'
{"seed":42,"budget":12,"program":{"kind":"tuple","parts":[{"kind":"affine","lo":-8,"hi":8,"scale":-2,"offset":5},{"kind":"integer","lo":-8,"hi":8},{"kind":"affine","lo":-8,"hi":8,"scale":0,"offset":100},{"kind":"affine","lo":-8,"hi":8,"scale":3,"offset":-4}]}}
JSON
```

Read the last three events in the trace.

| Callback | Raw choices | Tuple seen by the property |
| --- | --- | --- |
| 10 | 7, 3, −5, −8 | −9, 3, 100, −28 |
| 11 | 7, 3, 3, −8 | −9, 3, 100, −28 |
| 12 | 7, 3, −5, −5 | −9, 3, 100, −19 |

At callback 11, the third input changes from −5 to 3. Both become 100.
Inspect `choice_nodes` to see the difference. Callback 12 copies −5 into
the last field, where the rule `3*x - 4` yields −19.

Pass `'[@,#,@,@]'` to `GenerateProduct` with four integer sites.
The visitor receives the raw integers. Apply each transformation inside
the visitor. The worker checks that each arithmetic step fits `Int64`.

## When does one byte matter?

Open [CheckReplay](tests.pas) and compare its first two examples. Both
integers take 37 bytes, plus ten bytes to describe the choice. One has
seven low zero bytes. The other has eight.

| Low zero bytes | Raw body | Compressed body | Saved form |
| --- | ---: | ---: | --- |
| 7 | 47 | 47 | Raw |
| 8 | 47 | 46 | Compressed |

The flag costs a byte either way. In a tie the writer keeps the raw body.
Run `build/tests` to check both directions. The first example starts with
compressed input and saves it raw. The second starts raw and saves it
compressed. The test checks the complete Base64 string, including the flag.

## How many digits fit in a short recording?

This recording holds a single positive integer. Its 4,096-byte body
contains long stretches of zeros and two copies of `ABCDEFGHIJK`,
4,050 bytes apart. Count the decimal digits and check that saving
the number again reproduces every byte.

Save this as `digits.pas`. After `./build.sh`, run
`fpc -FEbuild -FUbuild digits.pas` and then `build/digits`.

```pascal
program Digits;
{$mode objfpc}{$H+}
uses IntegerTapes;
const Saved =
  'AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW';
var Number: TRecordedInteger;
begin
  Number := ReplayInteger(Saved, '0', StringOfChar('9',10000));
  WriteLn(Length(Number.Value), ' ', Number.Blob = Saved);
end.
```

Expect `9838 TRUE`. Try changing the upper bound from 10,000 nines
to 9,837. The reader rejects the same recording because its value
needs one more digit.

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
