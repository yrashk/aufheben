# Native F# scalar engine

The .NET 8 library in Hegel implements its own stream, choice sampling,
property loop, scalar reducer and raw replay. The separate Check project
hosts tests, the fixture verifier and the JSON-lines worker. Neither project
references C# Hegel or a native engine. Tested on Linux x64 with SDK 9.0.321
and runtime 8.0.34.

```sh
./test.sh
```

Reference Hegel/Hegel.fsproj and open Hegel.FSharp.

```fsharp
open System
open Hegel.FSharp

let settings = Settings(Seed = Nullable 2UL, TestCases = 1L)
let threshold (tc: TestCase) =
    let n = tc.Draw(Gen.int.Min(-100).Max(100), "n")
    if n >= 10 then failwith "counterexample"

let failure = Hegel.run(settings, threshold).Failures[0]
let replay = Settings(ReproduceFailure = [|failure.ReproduceBlob|])
let reproduced = Hegel.run(replay, threshold)
```

Hegel.test throws failures. Hegel.run returns the report. The API and
selected property examples adapt [Gen.fs and GenTests.fs at d5c3c738](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/csharp)
under [MIT](LICENSE.hegel). The generator follows libhegel 0.53.8.
See the [expm1 notice](LICENSE.expm1) and separate
[unmodified F# baseline](../../baselines/reports/fsharp.json).

## Checks

From properties in the pinned Python oracle environment, after building the library,

```sh
worker=../implementations/fsharp/Check/bin/Release/net8.0/Check.dll
python recheck.py reports/fsharp-scalar-before.json reports/fsharp-holdout.json --worker "dotnet $worker" --worker 'racket ../implementations/racket/worker.rkt'
python repeatability.py --worker dotnet "$worker"
python audit.py --family boolean --family integer --family wide --family threshold --family even --out /tmp/fsharp-audit.json --worker dotnet "$worker"
python differential.py --family probability-neighbors --family sparse-threshold --vary-budget --cases 32 --out /tmp/fresh.json --worker dotnet "$worker"
python differential.py --control --family integer --seed 4628297716282153373 --vary-budget --cases 12 --out /tmp/control.json --worker dotnet "$worker"
```

The final command deliberately corrupts forced flags. It exited nonzero
with nine differences. The native tests also reject truncated, incompatible,
unused and nonfailing tapes. The [first campaign](../../properties/reports/fsharp-scalar-before.json)
records a warm-up bug. See [F21](../../FINDINGS.md#f21-native-f-shifted-the-stream-after-warm-up)
for the reduced input and fix. The [holdout](../../properties/reports/fsharp-holdout.json)
adds 456 inputs from 19 families. The [historical audit](../../properties/reports/fsharp-audit.json)
is limited to the five selected families.

## Limits

The verifier compares Boolean, weighted Boolean, integer, affine, dependent, filter and flatmap runs.
It checks every choice and callback, including rejection, filter health
checks, exhaustion, shrink attempts, final results and actual tape replay.
It matched 469 runs, 16,200 callbacks and 134 replays. It skips 270 programs.

Gen supports bool, weightedBool, int, int64, bigint, constant, item, oneOf,
map, filter, bind, tuple2, tuple3 and gen expressions. Integer bounds must fit signed 128 bits.
Shrinking specializes in scalar threshold predicates. More complex failures
can replay without minimization. Repeated draw names, arbitrary composite mutation,
compressed tapes, broad exception classification, multiple failures,
databases, printed examples, profiles, target search, stateful tests,
collections, recursion, temporal generators, auto derivation and other
upstream APIs remain outside this initial scope.

## Related draws

The engine groups choice spans by generator label. After ten passing cases
it tries up to five proposals per fresh successful case, skipping seen
tapes and checking constraints. Mutation may repair an incompatible prefix
while replay requires every choice to match. The worker matched
[240 new programs](../../properties/reports/fsharp-dependent.json)
and [six historical families](../../properties/reports/fsharp-six-audit.json).
The adapter marks the final bounded integer in the dependent program
explicitly. Arbitrary user-defined dependencies need further testing.
