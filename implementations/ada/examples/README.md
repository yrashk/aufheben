# More examples

## How can one reading turn into four?

A meter has six units to divide equally among its readings. Check that
the sum never exceeds six. Run [the complete property](read_meter.adb)
with `./build.sh && build/read_meter`. The last two cases show how a
previous reading can become the next count.

```text
Case 10   Count 1   Values 4
Case 11   Count 4   Values 1 0 1 0
```

The count and the single reading in case 10 both range from zero to
six. The engine copies the reading 4 into the count. Each of the four
readings now gets just one unit. The original 4 no longer fits, so
the engine replaces it with 1 and draws three more readings.

The callback receives a one-based array. With no readings the loop
runs zero times and the sum stays zero.

```ada
for X of Values loop Sum := Sum + X; end loop;
pragma Assert (Sum <= 6);
```

Try passing `Multiple_Of => 2` to `Generate` to keep only even counts.
The callback sees discarded cases with `Accepted = False`. Only accepted
cases count toward the budget.

To see a failure, remove the filter, choose seed 1 and replace the
assertion with `pragma Assert (Sum < 6);`. The second case draws three
readings of 2 and uses the entire allowance.

## Why does the seventeenth reading go missing?

Suppose every sample of up to 17 readings fails. Try a single random
case so the engine can start with a nonempty sample.

```sh
./build.sh
build/worker <<'EOF'
{"seed":0,"budget":1,"program":{"kind":"counted","lo":0,"hi":17,"sized":true,"fail_at":0,"fail_through":17}}
EOF
```

The first case has 14 readings. During shrinking the engine twice asks
for 17 readings with room for only 16 fresh draws. Both attempts end
with `interrupted`. Look for a count of 17 followed by 16 values in
`draws`. The smallest failure is the empty sample, saved as
`AAEAAAAACgEAAAAA`. Its only choice is the count zero.

Call `Hegel.Counted.Run` with `Fail_Through => 17` to observe this
directly. Compare `Count` with `Values'Length` in the callback. A shorter
array indicates an interrupted attempt. The [native test](../tests.adb)
counts 69 callbacks, including both interrupted extensions.

## What if the empty sample passes?

Change the failure rule to require at least one reading. Run both lines
through the worker after building it.

```sh
build/worker <<'EOF'
{"seed":0,"budget":1,"program":{"kind":"counted","lo":0,"hi":4,"sized":true,"fail_at":1,"fail_through":4}}
{"op":"replay","program":{"kind":"counted","lo":0,"hi":4,"sized":true,"fail_at":2},"blob":"AAIAAAAACgEAAAABAAoBAAAAAA=="}
EOF
```

The first sample contains three readings. Removing all three makes the
property pass. Keeping **one reading of zero** still fails. That explains
the two numbers in the final `draws` array, `[1, 0]`. The second request
replays that recording with a failure threshold of two. The same reading
now passes.

Use `Fail_At => 1, Fail_Through => 4` with `Hegel.Counted.Run`.
The observer sees the count separately, so the final `Values` array is
`[0]`. The [native checks](../tests.adb) also try
`sized: false`. Both runs reach the same minimum. Sharing the maximum
changes the allowed range during shrinking and causes extra attempts.

## Can a filter rule out every failure?

Suppose a sample fails when it contains one or two readings. First accept
only pairs, then only groups of three. Keep the seed and budget fixed.

```sh
build/worker <<'EOF'
{"seed":0,"budget":12,"program":{"kind":"counted","lo":0,"hi":4,"sized":true,"fail_at":1,"fail_through":2,"multiple_of":2}}
{"seed":0,"budget":12,"program":{"kind":"counted","lo":0,"hi":4,"sized":true,"fail_at":1,"fail_through":2,"multiple_of":3}}
EOF
```

Look at the tenth draw in each trace. Both produce `[2, 1, 2]`, a count
of two followed by readings of one and two. The first run shrinks the
readings to zero. It cannot drop a reading because the filter rejects
odd counts. The second run rejects this very sample. Only counts of zero
and three survive, so all 12 accepted samples pass.

Use `Multiple_Of => 2, Fail_At => 1, Fail_Through => 2` in
`Hegel.Counted.Run`. The [native checks](../tests.adb) count 120 interrupted
attempts where a longer sample had only two readings available.

## Why did two readings change together?

Imagine a meter that fails only on batches of exactly four readings.
The property accepts even batch sizes. A shorter batch either passes or
gets rejected, so the reducer must keep all four positions.

```sh
build/worker <<'EOF'
{"seed":4,"budget":20,"program":{"kind":"counted","lo":0,"hi":4,"sized":false,"fail_at":4,"fail_through":4,"multiple_of":2}}
{"op":"replay","program":{"kind":"counted","lo":0,"hi":4,"sized":false,"fail_at":4,"fail_through":4,"multiple_of":2},"blob":"AXicY2UAAi5GIMECoRiwUgAFpQBB"}
EOF
```

The first number in each draw is the count. Follow the first failure
and the three shrink attempts marked `"accepted":true`.

| Step | Count | Readings |
| --- | ---: | --- |
| First failure | 4 | 2, 3, 4, 3 |
| Replace both threes together | 4 | 2, 0, 4, 0 |
| Clear the first reading | 4 | 0, 0, 4, 0 |
| Clear the third reading | 4 | 0, 0, 0, 0 |

The second request replays the last row directly. Even four zeros fail.

To watch just the improvements in Ada, call `Hegel.Counted.Run` and
print `Values` whenever the observer receives `Improved = True`. See
`Check_Exact_Ten` in the [native tests](../tests.adb) for a longer sample.

## Read a saved counterexample

A temperature alarm went off below −100. Run [examples/replay.adb](replay.adb)
with `./build.sh && build/replay` to find the exact reading that triggered it.

```ada
with Ada.Numerics.Big_Numbers.Big_Integers; use Ada.Numerics.Big_Numbers.Big_Integers;
with Ada.Text_IO; use Ada.Text_IO;
with Hegel.Recordings; use Hegel.Recordings;

procedure Replay is
   Saved : constant String := "AXicY2QAAi4mIFH/HwACZwGM";
   Reading : constant Recording := Replay_Integer (Saved, -200, 200);
begin
   Put_Line (To_String (Reading.Value));
   Put_Line (Boolean'Image (Reading.Value < -100));
end Replay;
```

You should see `-129` and `TRUE`. Change the threshold to −150 and rebuild.
The reading stays the same and the alarm turns off.

Now change the final character of `Saved` from `M` to `N`. That flips a single
bit in the checksum. Ada raises `Constraint_Error` before the property runs.
You can also get that exception with an intact recording if the bounds
exclude the saved value.

## Keep the first two readings

A meter saved three readings, 7, 9 and 128. A new check reads only the
first two and accepts readings through 9. Does the old recording still
work? Replace the body of [the replay example](replay.adb) with this
procedure and its imports.

```ada
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Hegel.Recordings; use Hegel.Recordings;

procedure Replay is
   Saved : constant String := "AXicY2YAAi5GIMEOoTgZuJiAVAMDAAP6ALY=";
   Pair : constant List_Recording := Replay_List (Saved, "0", "9", 2);
begin
   for V of Pair.Values loop
      Put_Line (To_String (V));
   end loop;
   Put_Line (To_String (Pair.Blob));
end Replay;
```

Run `./build.sh && build/replay`. The first two lines are `7` and `9`.
The last line is `AAIAAAAACgEAAAAHAAoBAAAACQ==`, a recording of just
those two readings. Try changing the final argument from 2 to 3. Ada
raises `Constraint_Error` because 128 exceeds the new upper bound. Change
the bound to `"128"` and all three readings return.

The [native tests](../tests.adb) also check the empty prefix and a recording
whose third choice is a Boolean.

## Can two readings share a limit of 65?

The meter now saves the number of readings first. The recording below
contains `2, 1, 33`. The two readings add up to just 34. Should they fit
under a shared limit of 65?

```ada
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Hegel.Recordings; use Hegel.Recordings;

procedure Replay is
   Saved : constant String := "AXicY2YAAi5GIMEEoRghlCIAAlUASQ==";
   Data : constant List_Recording :=
     Replay_Counted (Saved, Maximum => 66, Sized => True);
begin
   Put_Line ("Count " & To_String (Data.Values (1)));
   for I in 2 .. Data.Size loop
      Put_Line (To_String (Data.Values (I)));
   end loop;
end Replay;
```

Try this in [examples/replay.adb](replay.adb) with `./build.sh && build/replay`.
Start at 66. You should see `Count 2`, then `1` and `33`. Each reading
gets half of 66, so the second reading just fits.

Change 66 to 65. Integer division gives each reading 32. The first
reading cannot lend its unused allowance to the second, so Ada raises
`Constraint_Error`. Set `Sized => False` to give **each** reading the
full 65. Both readings fit again. The [tests](../tests.adb) cover all three cases.

### What fits in a counted recording?

You can replay up to **1,024 readings**. The count itself takes one more
slot. For a full recording, `Data.Size` is 1,025 and the last reading is
`Data.Values (1_025)`. Try the value of `Mixed` in [tests.adb](../tests.adb)
as `Saved` above, with `Maximum => 12_346, Sized => False`. The first
two readings are 12,345 and 12,346. They appear again at the very end.
The tests check that saving this 8,192-byte sequence reproduces the same
compressed recording.

## Why does sharing the limit change the result?

A meter trips when its readings add up to at least 13. Use the same seed
twice and give each run one sample. In the first run, each reading can
reach 10. In the second, the readings share that limit.

```sh
build/worker <<'EOF'
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"fail_at":13}}
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"sized":true,"fail_at":13}}
EOF
```

Both runs draw a count of three. The first draws **7, 3, 3** and trips
the meter. With shrinking disabled, four confirmations and the final
event keep those same readings. The second run caps each reading at
`floor(10 / 3) = 3`. It draws **2, 1, 1** and passes.

In Ada, pass `Fail_At => 13, Rule => Total_Without_Shrinking` to
`Hegel.Counted.Run`. The [native test](../tests.adb) also filters for
multiples of 13 to check that the count stays out of the total.

## When does an empty packet fail?

Try the meter example again with `"shrink":true`, `"fail_at":0`,
`"fail_through":13` and `"multiple_of":13`. The first packet still
contains **7, 3, 3**. Its total is 13. The reducer can remove every
reading because zero also passes the filter and falls inside the
failure window. The final draw `[0]` records just the count.

Use `Rule => Total_To_Empty` with `Fail_At => 0` in `Hegel.Counted.Run`.

## Read past an old stop

A sensor stored −1 and 4. A stop marker before each reading says the
reader may finish there. What happens when the property requires two
readings instead of one?

Try this in [examples/replay.adb](replay.adb) and run `./build.sh && build/replay`.

```ada
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Hegel.Recordings; use Hegel.Recordings;

procedure Replay is
   Saved : constant String := "AAUAAAABAAAKAQAAAP8BAAAKAQAAAAQBAA==";
begin
   for Minimum in 1 .. 2 loop
      declare
         Readings : constant List_Recording :=
           Replay_List (Saved, "-9", "9", Minimum, 3);
      begin
         for V of Readings.Values loop
            Put (To_String (V) & " ");
         end loop;
         New_Line;
      end;
   end loop;
end Replay;
```

The first line shows `-1`. The reader needs one value, so it ignores
the first stop and honors the second. The next line shows `-1 4`.
Both readings are now required, so the reader continues through both
stops. In each run the maximum is three. Setting the minimum equal to
the maximum would select a fixed list, which has no stop markers.

## When does compression win?

Replay two positive numbers. The second has the same set bit shifted
eight places to the left. That adds one zero byte to the saved integer.

| Value | Raw body | Compressed body | Ada saves |
| --- | ---: | ---: | --- |
| 2⁴⁸ | 17 bytes | 17 bytes | Raw |
| 2⁵⁶ | 18 bytes | 17 bytes | Compressed |

Try sending both recordings to the worker after building it. The first
input is compressed and the second is raw.

```sh
build/worker <<'JSON'
{"op":"replay","program":{"kind":"integer","lo":0,"hi":72057594037927936,"fail_at":0},"blob":"AXicY2QAAi52BhhgBAAA6AAU"}
{"op":"replay","program":{"kind":"integer","lo":0,"hi":72057594037927936,"fail_at":0},"blob":"AAEAAAAACggAAAAAAAAAAAAAAQ=="}
JSON
```

Look for `AAEAAAAACgcAAAAAAAAAAAAB` in the first reply and
`AXicY2QAAi4OBjhgBAABBwAV` in the second. Ada rebuilds each recording
from the choice it consumed. On a tie, it keeps the raw bytes. Compare
the two `Check_Blob` calls in [the tests](../tests.adb) to see the same
rule through the Ada API.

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

Use `[@,#,@,@]` with `Hegel.Products.Generate_Product` to request these
four fields. The visitor receives the raw integers. Apply the transformations
in that visitor. The worker uses signed 128-bit arithmetic for each step.

## How many digits fit in a short recording?

This recording holds a single positive integer. Its 4,096-byte body
contains long stretches of zeros and two copies of `ABCDEFGHIJK`,
4,050 bytes apart. Count the decimal digits and check that saving
the number again reproduces every byte.

Save this as `digits_count.adb`. After `./build.sh`, run
`gnatmake -gnat2022 -D build digits_count.adb -o build/digits -bargs -static`
and then `build/digits`.

```ada
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Hegel.Recordings; use Hegel.Recordings;

procedure Digits_Count is
   Saved : constant String :=
     "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW";
   Number : constant Decimal_Recording :=
     Replay_Decimal (Saved, "0", (1 .. 10_000 => '9'));
begin
   Put_Line (Natural'Image (Length (Number.Value)));
   Put_Line (Boolean'Image (To_String (Number.Blob) = Saved));
end Digits_Count;
```

Expect `9838` and then `TRUE`. Try changing the upper bound from 10,000 nines
to 9,837. The reader rejects the same recording because its value
needs one more digit.
