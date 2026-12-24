# Free Pascal

<!-- manual:2 -->

Can you reverse an account adjustment twice without changing the balance? A sign error can turn a credit into a debt. Check the rule for credits, debts and zero.

## Set up

Use Free Pascal 3.2.2 with its FCL and PasZLib units. On Debian install `fp-compiler fp-units-fcl fp-units-base`. Start at the repository root.

```sh
cd implementations/pascal
mkdir -p build
```

## Write a property

Open [examples/balance.pas](examples/balance.pas). Save a copy before trying the edit below.

```pascal
program Balance;
{$mode objfpc}
uses Hegel;

function Reversible(var TC: TCase): Boolean;
var
  Amount: Int64;
begin
  // Include negative balances so reversing a debit is tested too.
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
fpc -Fu. -FEbuild -FUbuild examples/balance.pas
build/balance
```

The program prints `Balance passed` after 100 cases.

## See it fail

Replace `-(-Amount)` with `-Amount` and rerun both commands. Negating a balance of 1 gives −1. The program exits with status 1 before the success message. Restore the double negation.

## Try it yourself

Would the same law hold for a transfer between two accounts? Draw a second amount with `TC.DrawInteger(-100, 100)`. Check that adding it and then subtracting it restores the first amount.

## Test a function

Open [examples/boxes.pas](examples/boxes.pas) and save a copy. A box holds a dozen eggs. Test a packing function against two requirements, enough room for every egg and less than one empty box.

```pascal
program Boxes;
{$mode objfpc}{$H+}
uses Hegel;

function BoxesNeeded(Eggs: Int64): Int64;
begin
  Result := (Eggs + 11) div 12;
end;

var
  Eggs: Int64;
  Failure: TFailure;

function Fits(var TC: TCase): Boolean;
var
  Spare: Int64;
begin
  // Starting at one excludes the separate empty-box policy.
  Eggs := TC.DrawInteger(1, 120);
  Spare := BoxesNeeded(Eggs) * 12 - Eggs;
  Result := (Spare >= 0) and (Spare < 12);
end;

begin
  if ParamCount = 1 then begin
    if not Replay(ParamStr(1), @Fits) then begin
      WriteLn('Still fails, eggs = ', Eggs);
      Halt(1);
    end;
    WriteLn('Saved case passed');
  end else begin
    if not Check(17, 64, @Fits, Failure) then begin
      WriteLn('Eggs = ', Eggs);
      WriteLn('Replay with build/boxes ', Failure.Blob);
      Halt(1);
    end;
    WriteLn('Packing passed');
  end;
end.
```

```sh
fpc -Fu. -FEbuild -FUbuild examples/boxes.pas
build/boxes
```

Expect `Packing passed`. Remove `+ 11` and rebuild. A single egg now gets zero boxes and the program prints `Eggs = 1`. Save the printed token for the replay below.

## What could still pass?

The inequalities require enough space and rule out a whole unused box. That pins down one answer for each positive input, but 64 trials need not visit all 120 inputs. An empty order is outside the range. Add `if BoxesNeeded(0) <> 0 then Halt(1);` before the argument check to exercise that boundary.

## Repeat a failure

With the bug still in place, run `build/boxes AAEAAAAACgEAAAAB`. The program prints `Still fails, eggs = 1` and exits with status 1. Restore `+ 11`, recompile and repeat that command. The same input now prints `Saved case passed`.

The four-argument `Check` records the first failing case, tries simpler choices and saves the reduced example in `Failure.Blob`. Pass `False` as a fifth argument to keep the original instead. `Replay` returns the current verdict for those choices. A missing, unused or incompatible draw raises `ECallbackReplay`.

If the property now draws fewer values, use `ReplayPrefix(Token, @Fits, Consumed)` with two separate `AnsiString` variables for the input and output. It returns the current verdict and writes the choices actually used to `Consumed`. A Boolean with probability zero or one replaces the old choice at that position, even at the end of the recording. Ordinary draws still need compatible saved values.

Keep `BoxesNeeded(1) = 1` as a regression and run `build/boxes` without arguments to check more orders.

For an order with several items, draw a count from 0 to 10 and then that many quantities from the same range. Try the deliberately false claim that every order is empty. With seed 275 and one trial, `Check` reduces `[3,7,3,3]` to `[1,0]`, one item with quantity zero. A smaller count lets it drop unused trailing draws. It skips proposals that need extra draws or violate a new bound. It cannot delete an arbitrary middle item or guarantee the smallest possible failure.
