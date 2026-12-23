# More examples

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

## When does an empty packet fail?

Try the meter example again with `"shrink":true`, `"fail_at":0`,
`"fail_through":13` and `"multiple_of":13`. The first packet still
contains **7, 3, 3**. Its total is 13. The reducer can remove every
reading because zero also passes the filter and falls inside the
failure window. The final draw `[0]` records just the count.

## How can two readings fit under a limit of 66?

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

## Do the first and last readings agree?

Try the same example with a longer recording. Replace the saved string
with this one, use `tc.DrawCounted(65600, sized: false)` and change the
failure condition to `readings.Count == 1024`.

```text
AXic7dmxDYBADANAB77KVIzG6ASJDdB31/jceQDXStLHRFb6HK5Uuqbs5Z28Q5IkSZIkSZIkSZIk//hd/Q91qyi4
```

The first and last readings are both **65,600**. Between them are
fourteen ones and 1,008 copies of 128. The last reading repeats a
pattern from 8,171 bytes earlier. The [native test](../Check/Tests.cs)
checks all 1,024 readings and verifies that saving them again gives
exactly this string.
