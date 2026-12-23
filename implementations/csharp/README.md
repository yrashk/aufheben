# C#

<!-- manual:2 -->

A payment terminal stores whole cents. Splitting an amount into major and minor units should preserve every cent.

## Set up

Install the .NET 8 SDK or a newer SDK with the .NET 8 targeting pack. Start at the repository root. Add the local class library to a new console project.

```sh
cd implementations/csharp
dotnet new console -n Change
dotnet add Change/Change.csproj reference Hegel/Hegel.csproj
```

## Write a property

Replace `Change/Program.cs`.

```csharp
using System;
using Hegel;

var settings = new Settings { Seed = 42, TestCases = 100 };
Property.Test(tc =>
{
    // The name identifies this draw in a failure report.
    int cents = tc.Draw(Generators.Integers().Min(0).Max(9999), "cents");
    int whole = cents / 100;
    int rest = cents % 100;
    if (100 * whole + rest != cents)
        throw new InvalidOperationException($"Lost change on {cents}");
}, settings);
Console.WriteLine("Change passed");
```

The generator includes zero and the largest four-digit amount. `Property.Test` runs the callback for each draw. Throw an exception when the amount changes.

## Run it

```sh
dotnet run --project Change
```

Look for `Change passed`.

## See it fail

Remove `+ rest` from the comparison. One cent becomes zero. The exception includes the amount that breaks the rule. Put `+ rest` back before rerunning.

## Try it yourself

Draw negative balances too by setting `.Min(-9999)`. Check whether the remainder has the sign you want for a refund.

## Test a function

Replace `Change/Program.cs` with a property for dispensing 25-cent coins.

```csharp
using System;
using Hegel;

static int Quarters(int cents) => cents / 25;

Property.Test(tc =>
{
    // Include zero to catch code that always returns at least one quarter.
    int cents = tc.Draw(Generators.Integers().Min(0).Max(9999), "cents");
    int left = cents - 25 * Quarters(cents);
    if (left < 0 || left >= 25)
        throw new InvalidOperationException($"Wrong change for {cents}");
}, new Settings { Seed = 42, TestCases = 100 });
Console.WriteLine("Quarters passed");
```

```sh
dotnet run --project Change
```

`Quarters passed` means each remainder fits between 0 and 24 cents. Add `+ 1` to `Quarters` and even a zero balance dispenses a coin.

## What could still pass?

The arithmetic assumes unlimited coins. A real dispenser can run out. Add a stock count and check that dispensing never exceeds it, even across two consecutive withdrawals.

## Repeat a failure

Keep seed `42` and 100 cases for a repeatable search. To capture a single failing input, assign the result of `Property.Run` to `run` instead of calling `Property.Test`. Pass `ReproduceFailure = [run.Failures[0].ReproduceBlob]` in a new `Settings` initializer with the same callback. Changing the sequence of draws can invalidate the recording.
