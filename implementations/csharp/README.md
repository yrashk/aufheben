# Native C# subset

## Save a failing input

Reference `Hegel/Hegel.csproj` in a .NET application. This property throws
when an integer reaches 10. The runner captures the exception in a report.

[Build with .NET](#build-with-net)

```csharp
using System;
using System.Linq;
using Hegel;

var settings = new Settings { Seed = 2, TestCases = 1 };
var report = Property.Run(tc =>
{
    int n = tc.Draw(Generators.Integers().Min(-100).Max(100), "n");
    if (n >= 10) throw new InvalidOperationException();
}, settings);
Console.WriteLine(report.Failures.Single().ReproduceBlob);
```

### What to expect

The program prints the failure blob. Pass it back through `ReproduceFailure`
to exercise the same input without searching again.

---

## Build with .NET

**Native adaptation.** This frontend retains upstream code and runs on a local engine.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

Hegel is a .NET 8 class library with no external package or native engine
dependency. Check is a separate standalone verifier, test runner and
JSON-lines worker. Tested on Linux x64 with SDK 9.0.321 and runtime 8.0.34.

```sh
./test.sh
dotnet Check/bin/Release/net8.0/Check.dll verify ../../fixtures
```

Reference Hegel/Hegel.csproj in an application.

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
  The verifier fails on unsupported programs. General
  composition shrinking and nondeterministic replay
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

## Addresses

Generators.Uuids() supports versions 1 through 5. Generators.IpAddresses()
can mix versions or select V4() or V6(). The IPv6 formatter comes from
the same pinned C# frontend under LICENSE.hegel. The portable adapter
uses packed IPv6 hex and also supports IPv4 networks and optional nil
UUIDs. The [first UUID campaign](../../properties/reports/csharp-uuid-before.json)
found two differences. The adapter had assigned its wrapper the same
mutation label as the UUID generator. Separating the labels fixed the
reduced 11-callback example. Rechecking that report together with the
Ruby address report matched 216 generated inputs and four witnesses.
The [fresh run](../../properties/reports/csharp-addresses.json) adds
240 matching inputs.

## Recursion

Generators.Recursive supports MaxDepth and MaxLeaves. Each draw tracks
branch arity and retries over-budget trees. The native tests adapt the
depth, size and invalid budget checks in CombinatorTests.cs. Replaying
the two Ruby-era tree campaigns matched 164 inputs. A [fresh tree run](../../properties/reports/csharp-tree.json)
matched 128 more. These comparisons exercise binary integer trees.
Recursive shrinking and arbitrary user-defined branching need further testing.

## Text and binary

Text, Characters and Binary count Unicode scalars and bytes respectively.
Text supports explicit alphabets, codepoint intervals and the ascii,
latin-1 and utf-8 codecs. The constants follow libhegel under LICENSE.hegel.
Native checks include a supplementary scalar and mixed binary/text replay.
The worker matched 240 prior inputs from ruby-strings.json and
[250 fresh inputs](../../properties/reports/csharp-strings.json).

## Floating point and replay

Doubles and Floats support inclusive and exclusive bounds and controls
for NaN, infinity and subnormals. Choice nodes store binary64 values
before narrowing. The worker compares the projected draw as hexadecimal
bits. The verifier matched 739 runs, 25,261 callbacks and 198 replays
without skipping programs. The native tests also replay both
[mixed tapes](../../properties/reports/mixed-replay.json) and reject
truncated copies. The reader accepts raw and zlib input, limiting expanded
tapes to 16 MiB including the raw prefix. The writer compresses tapes when the encoded result is shorter.

Recheck the 256 targeted and 648 general inputs from properties.

```sh
worker=../implementations/csharp/Check/bin/Release/net8.0/Check.dll
python recheck.py reports/csharp-floats.json reports/csharp-all.json --worker "dotnet $worker"
```

The Check worker supports mixed tuple generation and replay. After
`./test.sh`, run from this directory with no reference wheel required.

```sh
cd ../../properties
python -S mixed_campaign.py --offline reports/mixed-repeated.json --worker 'dotnet ../implementations/csharp/Check/bin/Release/net8.0/Check.dll'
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
worker="dotnet ../implementations/csharp/Check/bin/Release/net8.0/Check.dll"
reports=(reports/{list-multiple-high-before,list-minima-extra,list-extra-boundary}.json)
python list_replay.py --worker "$worker"
python recheck.py "${reports[@]}" --worker "$worker" --replay-only --check-fixed
python recheck.py "${reports[@]}" --worker "$worker" --replay --check-fixed
```

With SDK 9.0.321 all seven focused checks and all 114 histories
matched, including 55 original failures and 55 passing callbacks
after the threshold change.

### Counted sequences

`DrawCounted` draws an integer count and returns a read-only list of that
many big integers. With sizing enabled the element bound is the maximum
divided by the count, rounded down. The count is still recorded at zero.

```csharp
var report = Property.Run(tc =>
{
    var xs = tc.DrawCounted(6, sized: true);
    tc.Assume(xs.Count % 3 == 0);
    if (xs.Count > 0) throw new InvalidOperationException();
}, new Settings { Seed = 55, TestCases = 32 });
```

The example shrinks to three zeros. Use one counted sequence per callback.
For a count predicate, shrinking supports maxima through ten for a
positive minimum and through 65 when zero fails. The [native checks](Check/Tests.cs)
replay the reduced failure and check that removing the failure condition
causes the public runner to report a stale tape.

### How can two readings fit under a limit of 66?

The recording below holds three choices. The first asks for two readings.
The other two are 1 and 33. With sizing enabled, each can reach half
the maximum, rounded down.

```csharp
using System;
using Hegel;

var saved = new Settings { ReproduceFailure = ["AXicY2YAAi5GIMEEoRghlCIAAlUASQ=="] };
var report = Property.Run(tc =>
{
    var readings = tc.DrawCounted(66, sized: true);
    Console.WriteLine(string.Join(", ", readings));
    if (readings.Count == 2) throw new InvalidOperationException("two readings");
}, saved);
```

Expect `1, 33` and a failure report. Change 66 to 65 and the largest
allowed reading drops to 32. Replay raises `DidNotReproduceException`
before printing. Generation accepts maxima through 65. Replay accepts
maxima through `int.MaxValue` and checks the recorded count against
the remaining choices before allocating the array.

### Do the first and last readings agree?

Try the same example with a longer recording. Replace the saved string
with this one, use `tc.DrawCounted(65600, sized: false)` and change the
failure condition to `readings.Count == 1024`.

```text
AXic7dmxDYBADANAB77KVIzG6ASJDdB31/jceQDXStLHRFb6HK5Uuqbs5Z28Q5IkSZIkSZIkSZIk//hd/Q91qyi4
```

The first and last readings are both **65,600**. Between them are
fourteen ones and 1,008 copies of 128. The last reading repeats a
pattern from 8,171 bytes earlier. The [native test](Check/Tests.cs)
checks all 1,024 readings and verifies that saving them again gives
exactly this string.

### Unused text on a scalar tape

`AAIAAAAAAAAEAQAAAADYAAA=` contains a zero followed by one text
word, 0xD800. A property drawing only the integer can replay the zero.
Drawing the text rejects the surrogate. Truncating the last word makes
even the integer replay invalid because every record must be complete.
The [native tests](Check/Tests.cs) also cover 0x110000 and 0xFFFFFFFF.

## Child streams

Inside a property callback, create a child with its own draw cursor.

```csharp
var child = tc.Clone();
var x = child.Draw(Generators.BigIntegers().Min(0).Max(100));
if (x >= 17) throw new InvalidOperationException();
```

The child can also create children. Generation and replay support
interleaved integer and Boolean draws. Shrinking covers one integer or a pair at the end of a chain, and two
siblings that each draw one integer. Pairs share bounds or both start at
zero. Siblings may use distinct bounds and either callback order.
Mixed child shrinking remains open.
The native suite checks that the minimum is 17 across eight seeds and
that the same tape stops failing when the threshold changes to 18.

After building, run from `properties/` with the pinned Python oracle.

```bash
worker=../implementations/csharp/Check/bin/Release/net8.0/Check.dll
families=()
for f in clone-{streams,failures,cancellation,interleaved,idle-chain,shrink,window,offset-window,unsigned-seam}; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --vary-budget --seed 1452613 --cases 12 --out /tmp/csharp-streams.json --worker dotnet "$worker"
pairs=()
for f in $(python -c 'import json; print(*(b["family"] for b in json.load(open("reports/erlang-pairs.json"))["batches"]))'); do
  pairs+=(--family "$f")
done
python differential.py "${pairs[@]}" --vary-budget --seed 1452641 --cases 12 --out /tmp/csharp-pairs.json --worker dotnet "$worker"
python recheck.py /tmp/csharp-pairs.json reports/{branch-blocks-shrink,child-limits}.json --replay-only --check-fixed --exact-blob --worker "dotnet $worker"
python clone_prefix.py --worker csharp "dotnet $worker" --out /tmp/csharp-prefix.json
python report_matrix.py reports/{v-streams,stream-mutations,branch-blocks-before,branch-blocks,branch-probe}.json --worker csharp "dotnet $worker" --out /tmp/csharp-stream-check.json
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

To retain the first failure in a native test, set `Shrink = false` in `Settings`.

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

`tc.DrawCounted(8, sized: true)` returns just the readings. Use
`xs.Aggregate(BigInteger.Zero, (a, b) => a + b)` to add them.
