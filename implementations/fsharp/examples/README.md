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

To retain the first failure in a native test, pass `Shrink=false` to `Settings`.

## When does an empty packet fail?

Try the meter example again with `"shrink":true`, `"fail_at":0`,
`"fail_through":13` and `"multiple_of":13`. The first packet still
contains **7, 3, 3**. Its total is 13. The reducer can remove every
reading because zero also passes the filter and falls inside the
failure window. The final draw `[0]` records just the count.

## Why does a smaller budget invalidate a recording?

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

## Do the first and last readings agree?

Try the same example with a longer recording. Replace the saved string
with this one, use `tc.Draw(Gen.counted 65600 false, "readings")` and change the
failure condition to `readings.Length = 1024`.

```text
AXic7dmxDYBADANAB77KVIzG6ASJDdB31/jceQDXStLHRFb6HK5Uuqbs5Z28Q5IkSZIkSZIkSZIk//hd/Q91qyi4
```

The first and last readings are both **65,600**. Between them are
fourteen ones and 1,008 copies of 128. The last reading repeats a
pattern from 8,171 bytes earlier. The [native test](../Check/Program.fs)
checks all 1,024 readings and verifies that saving them again gives
exactly this string.
