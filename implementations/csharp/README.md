# Native C# subset

Hegel is a .NET 8 class library with no external package or native engine
dependency. Check is a separate standalone verifier, test runner and
JSON-lines worker. Tested on Linux x64 with SDK 9.0.321 and runtime 8.0.34.

```sh
./test.sh
dotnet Check/bin/Release/net8.0/Check.dll verify ../../fixtures
```

Reference Hegel/Hegel.csproj in an application.

```csharp
using Hegel;

var settings = new Settings { Seed = 2, TestCases = 1 };
var report = Property.Run(tc =>
{
    int n = tc.Draw(Generators.Integers().Min(-100).Max(100), "n");
    if (n >= 10) throw new InvalidOperationException();
}, settings);
Console.WriteLine(report.Failures.Single().ReproduceBlob);
```

Property.Test throws the failure. Property.Run returns the report.
To replay, use the same body and settings with
`ReproduceFailure = [report.Failures.Single().ReproduceBlob]`.
Replay checks the actual property and rejects incompatible tapes.

## What is covered

* Seeded Booleans, weighted Booleans, integers, longs and BigInteger,
  including the upstream one-sided bound expansion. Generator combinators
  include Map, Filter, FlatMap, LINQ selection, sampling, alternatives,
  pairs, lists and uniqueness. TestCase supports Draw, Assume and Reject.
* The portable adapter adds nested program compilation, dependent draws,
  sets, dictionaries, subsequences and permutations. Scalar and nonnegative
  list reduction specialize in the tested predicates. The verifier compares
  every recorded callback and replays each stored failure tape.
* The [source API](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/csharp)
  and selected test examples from PrimitiveGeneratorTests and CombinatorTests
  are adapted under [MIT](LICENSE.hegel). The stream and shrinking passes
  follow libhegel 0.53.8. See [expm1 notice](LICENSE.expm1).
  The [unmodified C# baseline](../../baselines/reports/csharp.json) remains separate.
* The current public subset omits reporting, full run statistics, printed
  examples, async bodies, xUnit, profiles, databases, stateful testing,
  multiple failures and target search. Only FilterTooMuch is modeled.
  The verifier counts unsupported frozen programs explicitly. General
  composition shrinking, compressed blobs and nondeterministic replay
  remain open. F# is a separate port target.

## Differential checks

Run from properties with the pinned Python oracle environment.

```sh
worker=../implementations/csharp/Check/bin/Release/net8.0/Check.dll
python recheck.py reports/csharp-core.json reports/csharp-holdout.json --worker "dotnet $worker"
python audit.py --out /tmp/csharp-audit.json --worker dotnet "$worker"
python differential.py --family sparse-threshold --vary-budget --cases 48 --out fresh.json --worker dotnet "$worker"
python differential.py --control --family integer --seed 4628297716282153373 --vary-budget --cases 12 --out /tmp/control.json --worker dotnet "$worker"
```

The last command intentionally changes forced flags and should exit nonzero.
It found 9 differences. The [original campaign](../../properties/reports/csharp-core.json)
has 912 inputs. Three exposed an extra negative trial during integer prefix
reduction. Hegel reduced the discrepancy to a single-case run with divisor
13, bounds ±260 and seed 8202870436611261188. The [holdout](../../properties/reports/csharp-holdout.json)
adds 200 inputs including lists and wide bounds. The [audit](../../properties/reports/csharp-audit.json)
covers 3,224 historical inputs and 12 reduced witnesses in 3,208 distinct comparisons.
