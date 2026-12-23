# Free Pascal

<!-- manual:1 -->

A balance can be a credit, a debt or exactly zero. Check that changing its sign twice always restores the starting balance.

## Set up

Use Free Pascal 3.2.2 with its standard units. The example compiles the local `Hegel` and `WideInts` units. Start at the repository root.

```sh
cd implementations/pascal
mkdir -p build
```

## Write a property

Open [balance.pas](balance.pas).

```pascal
program Balance;
{$mode objfpc}
uses Hegel;

function Reversible(var TC: TCase): Boolean;
var
  Amount: Int64;
begin
  Amount := TC.DrawInteger(-100, 100);
  Result := -(-Amount) = Amount;
end;

begin
  if not Check(42, 100, @Reversible) then Halt(1);
  WriteLn('Balance passed');
end.
```

`Check` takes a seed, a case budget and a pointer to the callback. `DrawInteger` includes both bounds. The small range keeps negation safe even at the endpoints.

## Run it

```sh
fpc -FEbuild -FUbuild balance.pas
build/balance
```

The program prints `Balance passed` after 100 cases.

## See it fail

Replace `-(-Amount)` with `-Amount` and rerun both commands. Negating a balance of 1 gives −1. The program exits with status 1 before the success message. Restore the double negation.

## Try it yourself

Draw a second amount with `TC.DrawInteger(-100, 100)`. Check that adding it and then subtracting it restores the first amount.

## Test a function

Create `boxes.pas`. A box holds a dozen eggs. Test a packing function against two requirements, enough room for every egg and less than one empty box.

```pascal
program Boxes;
{$mode objfpc}
uses Hegel;

function BoxesNeeded(Eggs: Int64): Int64;
begin
  Result := (Eggs + 11) div 12;
end;

function Fits(var TC: TCase): Boolean;
var
  Eggs, Spare: Int64;
begin
  Eggs := TC.DrawInteger(1, 120);
  Spare := BoxesNeeded(Eggs) * 12 - Eggs;
  Result := (Spare >= 0) and (Spare < 12);
  if not Result then WriteLn('Eggs = ', Eggs);
end;

begin
  if not Check(17, 64, @Fits) then Halt(1);
  WriteLn('Packing passed');
end.
```

```sh
fpc -FEbuild -FUbuild boxes.pas
build/boxes
```

Expect `Packing passed`. Remove `+ 11` and rebuild. A single egg now gets zero boxes and the program prints `Eggs = 1`. Restore `+ 11` to round up.

## What could still pass?

The two inequalities determine the number of boxes for positive quantities. Check the empty order explicitly as well. A warehouse may treat a shipment with zero eggs as a separate case.

## Repeat a failure

Rerun `build/boxes` with the bug present. Preserve seed 17, budget 64 and the draw order. A budget of one changes the first draw.

**API gap** The general `Check` function returns only a Boolean. It does not shrink the callback failure or return a replay token, so print the input inside `Fits`.
