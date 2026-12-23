# Ada

<!-- manual:1 -->

Negating a signed quantity twice should restore its value. A small range keeps both operations representable, even on the negative side.

## Set up

Use GNAT 14 with Ada 2022 support on a 64-bit Linux system. These examples use the local `Hegel` package. Start at the repository root.

```sh
cd implementations/ada
mkdir -p build
```

## Write a property

Open [example.adb](example.adb).

```ada
with Hegel; use Hegel;
with Ada.Text_IO; use Ada.Text_IO;
procedure Example is
   function In_Range (TC : in out Test_Case) return Boolean is
      X : constant Number := Draw_Integer (TC, -100, 100);
   begin
      return X in -100 .. 100 and -(-X) = X;
   end In_Range;
   Result : Outcome;
begin
   Check (42, 100, In_Range'Access, Result);
   Put_Line (Result'Image);
end Example;
```

`Draw_Integer` picks a value between −100 and 100 inclusive. `Check` calls `In_Range` up to 100 times and stops when the function returns `False`.

## Run it

```sh
gnatmake -gnat2022 -D build example.adb -o build/example
build/example
```

Look for `PASSED`.

## See it fail

Replace `-(-X) = X` with `-X = X`, then rebuild and run. Zero still works, but 1 becomes −1. The program prints `FALSIFIED`. Restore the second negation and rebuild.

## Try it yourself

Check the identity `abs (-X) = abs X` in the same range. Increase the lower bound to 1 if you want every sample to be nonzero.

## Test a function

Create `trays.adb` to calculate the fewest six-place trays needed for a batch of pastries.

```ada
with Hegel; use Hegel;
with Ada.Text_IO; use Ada.Text_IO;

procedure Trays is
   function Trays_Needed (Items : Number) return Number is
     ((Items + 5) / 6);

   function Fits (TC : in out Test_Case) return Boolean is
      Items : constant Number := Draw_Integer (TC, 0, 120);
      Count : constant Number := Trays_Needed (Items);
   begin
      return Count * 6 >= Items and (Count - 1) * 6 < Items;
   end Fits;

   Result : Outcome;
begin
   Check (42, 100, Fits'Access, Result);
   Put_Line (Result'Image);
end Trays;
```

```sh
gnatmake -gnat2022 -D build trays.adb -o build/trays
build/trays
```

`PASSED` means the trays held the batch and one fewer would have fallen short. Replace `(Items + 5) / 6` with `Items / 6`. The calculation returns zero trays for one pastry.

## What could still pass?

Six items fit exactly. Check 5, 6 and 7 explicitly so a change from rounding up to always adding one cannot escape by chance. Decide separately whether an empty order needs a tray.

## Repeat a failure

Rebuild with the failing edit and repeat `Check` with seed `42` and budget `100`.

**API gap** The Boolean callback API returns only `Passed` or `Falsified`. It has no automatic shrinking or replay token. To see the actual failing draw, print `Items'Image` inside `Fits` before returning `False`.
