# Native F# engine

## Replay the same exception

Reference `Hegel/Hegel.fsproj`. Run a threshold check with a single generated
integer, then use its failure blob as the input for a second run.

[Checks](#checks)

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

### What to expect

Inspect `reproduced.Failures` to see the repeated failure. Raising the
threshold above 100 makes the original assertion impossible to break.

---

**Native adaptation.** This frontend retains upstream code and runs on a local engine.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

The .NET 8 library in Hegel implements its own stream, choice sampling,
property loop, scalar and list reducers, and failure replay. The separate Check project
hosts tests, the fixture verifier and the JSON-lines worker. Neither project
references C# Hegel or a native engine. Tested on Linux x64 with SDK 9.0.321
and runtime 8.0.34.

```sh
./test.sh
```

Reference Hegel/Hegel.fsproj and open Hegel.FSharp.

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
python audit.py --out /tmp/fsharp-audit.json --worker dotnet "$worker"
python differential.py --family probability-neighbors --family sparse-threshold --vary-budget --cases 32 --out /tmp/fresh.json --worker dotnet "$worker"
python differential.py --control --family integer --seed 4628297716282153373 --vary-budget --cases 12 --out /tmp/control.json --worker dotnet "$worker"
```

The final command deliberately corrupts forced flags. It exited nonzero
with nine differences. The native tests also reject truncated, incompatible
and nonfailing tapes. A failure may occur before the last choice. The [first campaign](../../properties/reports/fsharp-scalar-before.json)
records a warm-up bug. See [F21](https://yrashk.com/aufheben/findings.html#F21)
for the reduced input and fix. The [holdout](../../properties/reports/fsharp-holdout.json)
adds 456 inputs from 19 families. The [original audit](../../properties/reports/fsharp-audit.json)
covered five families. The command above now exercises all eight historical families.

## Limits

The verifier compares Boolean, weighted Boolean, integer, affine, dependent,
filter, flatmap and collection programs.
It checks every choice and callback, including rejection, filter health
checks, exhaustion, shrink attempts, final results and actual tape replay.
It matched 739 runs, 25,261 callbacks and 198 replays including floats.

Gen supports bool, weightedBool, int, int64, bigint, constant, item, oneOf,
map, filter, bind, tuple2, tuple3, list, array, set, mapOf and gen expressions.
Gen.bigint defaults to signed 128-bit bounds. Explicit bounds can exceed
that range. See the [wide integer campaign](../../properties/reports/fsharp-wide.json).
Shrinking specializes in scalar thresholds and nonnegative list sums.
More complex failures
can replay without minimization. Repeated draw names, arbitrary composite mutation,
broad exception classification, multiple failures,
databases, printed examples, profiles, target search, stateful tests,
temporal generators, auto derivation and other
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

## Collections and reduction

The typed API supports size bounds and list or array uniqueness by value
or key. The worker also compiles nested sequences, tuples, branches, sets,
dictionaries, permutations and subsequences. The portable dictionary
generator selects from a shrinking pool of keys. The public map generator
draws pairs and rejects duplicate keys.

The list reducer operates on both element values and the interleaved
continuation flags. Its tests include a 94-callback run that ends at
`[9]`, interrupted partial tapes, exact blob replay and a wrong-type control.
General collection shrinking, custom predicates and negative sums need
further work.

```sh
# From properties after building Check
worker=../implementations/fsharp/Check/bin/Release/net8.0/Check.dll
python recheck.py reports/fsharp-collections.json reports/fsharp-sums.json --worker "dotnet $worker"
python recheck.py reports/sum-triplets.json reports/sum-triplets-fresh.json reports/sum-triplets-repeat.json --worker "dotnet $worker"
```

## Addresses

Gen.ipAddress returns strings and supports V4() and V6(). Gen.guid returns
Guid values and Version accepts 1 through 5. The portable worker also
handles IPv4 network restrictions and optional nil UUIDs. It encodes IPv6
as 16 bytes in hexadecimal and UUIDs as 32 hexadecimal digits. Native
checks cover version and variant bits and mapped IPv6 formatting.
The worker matched 606 saved inputs and four reduced cases from the Ruby
and C# campaigns. The [fresh run](../../properties/reports/fsharp-addresses.json)
includes 64 inputs each for IPv4, IPv6, UUID and IPv4 network boundaries.

## Recursion

Gen.recursive supports MaxDepth and MaxLeaves. Branch arity estimates
persist across retries within a draw. Child generators expire when the
draw ends. The verifier matched 842 previously generated programs from
the trees, tree-budgets, typescript-trees, ruby-tree and csharp-tree
reports and [144 fresh programs](../../properties/reports/fsharp-trees.json).
The portable comparison covers binary trees with integer leaves.
Shrinking trees and arbitrary branching still need differential tests.

## Unicode and binary data

Gen.string measures length in Unicode scalars and supports alphabets,
codepoint ranges and ASCII, Latin-1 and UTF-8 filters. Gen.char draws a
single non-surrogate UTF-16 code unit. Gen.bytes returns a copy so caller
mutation cannot corrupt the tape. The native checks replay a mixed byte
and supplementary scalar failure after changing the returned array.
The worker matched 586 saved inputs from csharp-strings, ruby-strings
and unicode-seams plus [288 fresh ones](../../properties/reports/fsharp-strings.json).
Character categories and regular expression generators remain open.

## Floating point and replay

Gen.float and Gen.float32 sample binary64 choices before width projection.
The verifier checks IEEE bits, including signed zero. The engine compresses
tapes when shorter and accepts raw and zlib input up to 16 MiB decoded. Native checks
exercise both Rust encodings from [mixed replay](../../properties/reports/mixed-replay.json).
See [the float campaign](../../properties/reports/fsharp-floats.json) and
[the 57-family campaign](../../properties/reports/fsharp-all.json).

The Check worker supports mixed tuple generation and replay. After
`./test.sh`, run from this directory with no reference wheel required.

```sh
cd ../../properties
python -S mixed_campaign.py --offline reports/mixed-repeated.json --worker 'dotnet ../implementations/fsharp/Check/bin/Release/net8.0/Check.dll'
```

The [fixed pair checks](../../properties/README.md#fixed-pair-worker-rechecks)
cover one fixed-size collection with two integers in 0…hi and a positive
sum threshold. The reducer confirms failures, replays interrupted attempts
and redistributes values. The worker can also replay a shorter failing
prefix and return its consumed choices.

The [F218 regression](../../properties/reports/pair-order.json) tests
probe order after sorting improves a pair. With seed `8802065995614469676`,
budget 3 and two integers in 0…9, fail at a sum of 7. At trace index 33
the reducer must try `[0, 1]` before two interrupted attempts. Scheduling
the probes separately keeps them in order even when sorting moves earlier
on the next sweep. Both orders produce the same final pair `[0, 7]`.

The worker checks list sums against both inclusive bounds when
`fail_through` is supplied. The test for seed 9, budget 16 and two
integers in 0…9 checks the window 7…9. The pair `[8, 3]` passes above
the window, `[7, 2]` fails on the upper bound, and the minimum `[0, 7]`
fails on the lower bound. Replaying its blob after changing the window
to 5…6 or 8…9 must pass without changing the consumed tape.

### Forced list markers on replay

For lists of one or two items the first decision always continues.
Explicit replay consumes its slot even if it says stop or contains an
integer. After two elements the end of the list is forced, so replay
can reconstruct a missing final marker. The decision between the two
items still requires a Boolean, and the elements must match their
declared type and bounds. Shrink trials still check the proposed slots
strictly. See the [F220 probes](../../properties/list_markers.py).

## Repeated choices during list shrinking

Variable lists with more than two required elements now enter the
integer list reducer. In the [required-list campaign](../../properties/README.md#required-list-elements-and-repeated-choices)
the old engine skipped confirmation and went straight to the final
callback. That made the first comparison report unexpected choice nodes.

The reducer finds repeated sequences of one to four typed choices and
checks whether corresponding flags are forced in the same positions.
Different deletions may consume the same incomplete tape. At seed 1451875
with one case and three or four integers in 0–2, the native tests check
three interruptions in a row and replay both reduced sum failures.
This check covers nonnegative integer lists with a sum threshold.

With SDK 9.0.321 the worker matched all 88 generated programs, both
reductions, 90 independent replays and 90 changed thresholds.

## Pass order and replay after a threshold change

The list scheduler gives first priority to passes that shortened the
choice tape and second priority to those that improved values. Ties
retain the previous sweep's order. A transfer preserving the sum can
move independently of joint lowering. At seed 1451900, budget 3 and
sum threshold 9, the native regression checks the deletion to `[3,3,3]`,
the next six probes and the total of 198 calls.

Replaying the resulting tape at threshold 10 raises
`DidNotReproduceException` through the public API. For a standalone list
replay with a supplied sum threshold, the comparison worker returns the
completed passing callback and re-encodes just the consumed choices.
Invalid choices, truncation and a missing threshold remain errors.

Run from `properties/` with Bash after building Check.

```bash
worker="dotnet ../implementations/fsharp/Check/bin/Release/net8.0/Check.dll"
reports=(reports/{list-multiple-high-before,list-minima-extra,list-extra-boundary}.json)
python list_replay.py --worker "$worker"
python recheck.py "${reports[@]}" --worker "$worker" --replay-only --check-fixed
python recheck.py "${reports[@]}" --worker "$worker" --replay --check-fixed
```

With SDK 9.0.321 all seven focused checks and all 114 histories
matched, including 55 original failures and 55 passing callbacks
after the threshold change.

### Counted sequences

The local generator `Gen.counted maximum sized` returns an integer array.
The first integer choice determines its length. With sizing enabled,
the upper element bound is the maximum divided by the length, rounded
down. An empty array consumes just the count.

```fsharp
open System
open Hegel.FSharp

let settings = Settings(Seed=Nullable 55UL, TestCases=32L)
let property (tc:TestCase) =
    let xs = tc.Draw(Gen.counted 6 true, "values")
    tc.Assume(xs.Length % 3 = 0)
    if xs.Length > 0 then failwith "nonempty multiple of three"

let failure = Hegel.run(settings, property).Failures[0]
let reduced = unbox<int[]> failure.Draws["values"]
```

The reduced array contains three zeros. Use a single counted draw and
a length-only predicate. Maxima through 65 are supported for generation
and failures at zero. Positive failing minima require maxima of ten or less.

With SDK 9.0.321 the [counted checks](../../properties/README.md#counted-draws-and-replay)
matched all 432 SBCL and Rust cases, 64 complete shrink histories, 975
shrunk tape checks and 1,799 unshrunk tape checks. The [native tests](Check/Program.fs)
include direct failure replay, a changed threshold and the repeated-element
regression at seed 16.

### Why does a smaller budget invalidate a recording?

Replay two readings under a shared allowance of 66. Each may reach 33.

```fsharp
open Hegel.FSharp

let saved = Settings(ReproduceFailure=[|"AXicY2YAAi5GIMEEoRghlCIAAlUASQ=="|])
let inspect (tc:TestCase) =
    let readings = tc.Draw(Gen.counted 66 true, "readings")
    if readings.Length = 2 then failwith "two readings"

let failure = Hegel.run(saved, inspect).Failures[0]
let values = unbox<int[]> failure.Draws["readings"]
```

Inspect `values` for `[|1; 33|]`. Change 66 to 65 and the limit per
reading drops to 32. Replay raises `DidNotReproduceException`.
Replay accepts maxima through `System.Int32.MaxValue` and checks that
the tape contains enough choices before allocating the array.

### Do the first and last readings agree?

Try the same example with a longer recording. Replace the saved string
with this one, use `tc.Draw(Gen.counted 65600 false, "readings")` and change the
failure condition to `readings.Length = 1024`.

```text
AXic7dmxDYBADANAB77KVIzG6ASJDdB31/jceQDXStLHRFb6HK5Uuqbs5Z28Q5IkSZIkSZIkSZIk//hd/Q91qyi4
```

The first and last readings are both **65,600**. Between them are
fourteen ones and 1,008 copies of 128. The last reading repeats a
pattern from 8,171 bytes earlier. The [native test](Check/Program.fs)
checks all 1,024 readings and verifies that saving them again gives
exactly this string.

### Unused text on a scalar tape

`AAIAAAAAAAAEAQAAAADYAAA=` contains a zero followed by one text
word, 0xD800. A property drawing only the integer can replay the zero.
Drawing the text rejects the surrogate. Truncating the last word makes
even the integer replay invalid because every record must be complete.
The [native tests](Check/Program.fs) also cover 0x110000 and 0xFFFFFFFF.

## Child streams

Inside a property callback, create a child with its own draw cursor.

```fsharp
let child = tc.Clone()
let x = child.Draw(Gen.int.Min(0).Max(100))
if x >= 17 then failwith "counterexample"
```

The child can also create children. Generation and replay support
interleaved integer and Boolean draws. Shrinking covers one or two integers at the
end of a chain, plus two immediate siblings with one integer each in either
draw order. Within a single child, pairs need identical bounds or two
ranges starting at zero. Mixed types and larger child trees remain open.
The native suite checks that the minimum is 17 across eight seeds and
that the same tape stops failing when the threshold changes to 18.
The pair tests also count accepted and interrupted trials, replay each
failure and check that raising the sum threshold repairs it. All 204
fresh varied-budget runs below matched across the 17 pair families.

After building, run from `properties/` with the pinned Python oracle.

```bash
worker=../implementations/fsharp/Check/bin/Release/net8.0/Check.dll
families=()
for f in clone-{streams,failures,cancellation,interleaved,idle-chain,shrink,window,offset-window,unsigned-seam}; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --vary-budget --seed 1452614 --cases 12 --out /tmp/fsharp-streams.json --worker dotnet "$worker"
pairs=()
for f in clone-{siblings,sibling-window,pair,pair-nested,pair-positive,pair-negative,pair-window,pair-above,pair-below,pair-wide,pair-limits,sibling-bounds,pair-primitive,sibling-offsets,pair-limit-window,sibling-seams,pair-transfer}; do
  pairs+=(--family "$f")
done
python differential.py "${pairs[@]}" --vary-budget --seed 1452642 --cases 12 --out /tmp/fsharp-pairs264.json --worker dotnet "$worker"
python clone_prefix.py --worker fsharp "dotnet $worker" --out /tmp/fsharp-prefix.json
python report_matrix.py reports/{v-streams,stream-mutations,branch-blocks-before,branch-blocks,branch-probe}.json --worker fsharp "dotnet $worker" --out /tmp/fsharp-stream-check.json
```

## Why does sharing the limit change the result?

A meter trips at a total of 13. Keep the seed and budget fixed and
change only how the meter divides a limit of 10 between readings.

```sh
dotnet Check/bin/Release/net8.0/Check.dll <<'EOF'
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"fail_at":13}}
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"sized":true,"fail_at":13}}
EOF
```

Both runs draw a count of three. The first draws **7, 3, 3** and trips
the meter. With shrinking disabled, four confirmations and the final
event retain the same readings. Sharing the limit caps each reading at
`floor(10 / 3) = 3`. The second run draws **2, 1, 1** and passes.

To retain the first failure in a native test, pass `Shrink=false` to `Settings`.

## Why keep one reading?

Suppose the meter should always read zero. Send this check to the worker.

```sh
dotnet Check/bin/Release/net8.0/Check.dll <<'EOF'
{"seed":38,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":true,"fail_at":1}}
EOF
```

The first packet `[3,1,10,4]` contains three readings totaling **15**.
An empty packet passes. Keeping just the first reading still trips the
meter, and changing that reading to zero makes the check pass. The final
`[1,1]` means one reading of **1**.

Change the seed to `275`. This time the readings are **7, 3, 3**.
Look for the two accepted steps. First the meter still trips on **7**
alone, then it still trips when the reducer lowers **7** to **1**.
The two interrupted `[7]` attempts between them treat 7 as a count
without any readings to follow it.

## When does an empty packet fail?

Try the meter example again with `"shrink":true`, `"fail_at":0`,
`"fail_through":13` and `"multiple_of":13`. The first packet still
contains **7, 3, 3**. Its total is 13. The reducer can remove every
reading because zero also passes the filter and falls inside the
failure window. The final draw `[0]` records just the count.

## Does the count belong in the total?

The saved choices are `[2, 3, 4, 8]`. Read the first number as an
instruction to take two readings. Their total is **7**. The spare 8
drops out of the new recording.

```sh
dotnet Check/bin/Release/net8.0/Check.dll <<'EOF'
{"op":"replay","program":{"kind":"counted","lo":0,"hi":8,"fail_at":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":8,"fail_at":7,"fail_through":7,"multiple_of":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
EOF
```

The count check passes because 2 is below 7. The total check fails
at exactly 7. Both return `[2, 3, 4]` and the same shorter recording.
Change `multiple_of` to 2. The odd total now fails the filter, so the
worker reports an error before checking the failure window.

`tc.Draw(Gen.counted 8 true)` returns just the readings. Use
`Array.sumBy (fun (x:int) -> bigint x) xs` to widen each value before adding it.
