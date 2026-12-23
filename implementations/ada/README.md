# Ada

<!-- manual:2 -->

Can a refund be reversed without changing its amount? A small signed range lets us explore both charges and refunds without overflowing on negation.

## Set up

Use GNAT 14 with Ada 2022 support on 64-bit Linux and install the zlib development package (`zlib1g-dev` on Debian). Start at the repository root.

```sh
cd implementations/ada
mkdir -p build
```

## Write a property

Open [examples/example.adb](examples/example.adb). Keep a backup before trying the edits.

```ada
with Ada.Command_Line; use Ada.Command_Line;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Hegel; use Hegel;
with Hegel.Recordings; use Hegel.Recordings;

procedure Example is
   X : Number;
   function In_Range (TC : in out Test_Case) return Boolean is
   begin
      -- The case records this signed draw so a failure can be replayed.
      X := Draw_Integer (TC, -100, 100);
      return X in -100 .. 100 and -(-X) = X;
   end In_Range;

   Result : Run_Result;
begin
   Check (42, 100, In_Range'Access, Result);
   Put_Line (Result.Status'Image);
   if Result.Status = Falsified then
      Put_Line ("Failing input = " & X'Image);
      Put_Line (To_String (Result.Blob));
      Set_Exit_Status (Failure);
   end if;
end Example;
```

`Draw_Integer` chooses a value from −100 through 100 inclusive. The callback returns `False` if negating twice changes the amount. With a `Run_Result`, `Check` records the failing choices and calls the property again to try simpler amounts. Each call overwrites `X` so the program can print the final input.

## Run it

```sh
gnatmake -gnat2022 -I. -D build examples/example.adb -o build/example
build/example
```

`PASSED` means all 100 generated cases satisfied the property.

## See it fail

Replace `-(-X) = X` with `-X = X`. Rebuild and run both commands again. Zero still works. With seed 42 the runner finds a negative input and shrinks it to **−1**. The program prints `FALSIFIED`, `Failing input = -1` and `AAEAAAAACgEAAAD/`, then exits with status 1. Restore the second negation and rebuild.

## Try it yourself

With the failing edit in place, change the lower bound to 1 in both the draw and the range check. Which amount can the runner now reach as it moves toward zero?

## Test a function

Open [examples/trays.adb](examples/trays.adb). A bakery needs enough six-place trays for every pastry, and one fewer tray should always fall short. These two checks let us judge the answer without repeating the rounding formula.

```ada
with Ada.Command_Line; use Ada.Command_Line;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;
with Hegel; use Hegel;
with Hegel.Recordings; use Hegel.Recordings;

procedure Trays is
   function Trays_Needed (Items : Number) return Number is
     ((Items + 5) / 6);

   Items : Number;
   function Fits (TC : in out Test_Case) return Boolean is
      Count : Number;
   begin
      -- Include zero to exercise the empty tray calculation.
      Items := Draw_Integer (TC, 0, 120);
      Count := Trays_Needed (Items);
      return Count * 6 >= Items and (Count - 1) * 6 < Items;
   end Fits;

   Result : Run_Result;
begin
   if Argument_Count = 0 then
      Check (42, 100, Fits'Access, Result);
   else
      Replay (Argument (1), Fits'Access, Result);
   end if;
   Put_Line (Result.Status'Image);
   if Result.Status = Falsified then
      Put_Line ("Items" & Items'Image);
      Put_Line (To_String (Result.Blob));
      Set_Exit_Status (Failure);
   end if;
exception
   when Invalid_Recording =>
      Put_Line ("Invalid recording");
      Set_Exit_Status (Failure);
end Trays;
```

```sh
gnatmake -gnat2022 -I. -D build examples/trays.adb -o build/trays
build/trays
```

Expect `PASSED`. Replace `(Items + 5) / 6` with `Items / 6` and rebuild. One pastry now gets zero trays. The program prints `FALSIFIED`, `Items 1` and the recording `AAEAAAAACgEAAAAB`.

## What could still pass?

The two inequalities pin down the tray count for each tested order. A sample can still miss exact multiples of six. Try fixed draws of 5, 6 and 7 by setting both bounds to the same value. One tray must hold six pastries and the seventh must start a second tray.

## Repeat a failure

Run `build/trays AAEAAAAACgEAAAAB` with the failing edit. This calls `Replay` once with one pastry. Running without an argument starts the full search with seed 42 and up to 100 cases. `Result.Initial_Blob` preserves the first failing input and `Result.Blob` preserves the reduced input.

Keep the draws compatible. A changed type or a bound that excludes one pastry yields `Invalid recording`. The reducer tries one choice at a time, so it can miss smaller failures requiring several simultaneous changes. Restore the rounding formula, rebuild and repeat the one-pastry command. Keep that case as a regression expecting `PASSED`.
