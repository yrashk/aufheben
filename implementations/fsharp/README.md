# F#

<!-- manual:2 -->

A table of readings has numbered rows. Check the conversion between the one-based numbers a reader sees and zero-based array indices.

## Set up

Install the .NET 8 SDK with F# Interactive. Start at the repository root. The script will load the compiled library directly.

```sh
cd implementations/fsharp
dotnet build Hegel/Hegel.fsproj -c Release
```

## Write a property

Create `Rows.fsx`.

```fsharp
#r "Hegel/bin/Release/net8.0/Hegel.dll"
open System
open Hegel.FSharp

let settings = Settings(Seed = Nullable 42UL, TestCases = 80L)
let rowNumber (tc: TestCase) =
    // Row numbers start at one. Both endpoints can be drawn.
    let row = tc.Draw(Gen.int.Min(1).Max(500), "row")
    let index = row - 1
    if index + 1 <> row then failwithf "Lost row %d" row

Hegel.test(settings, rowNumber) |> ignore
printfn "Rows passed"
```

`Gen.int` produces valid row numbers, including the first and last. The callback converts each number to an index and back. `failwithf` signals a counterexample.

## Run it

```sh
dotnet fsi Rows.fsx
```

Look for `Rows passed`.

## See it fail

Change `row - 1` to `row`. The first row now comes back as row 2. Restore the subtraction and run the script again.

## Try it yourself

Draw the table size first. Use that value as the upper bound for the row generator.

## Test a function

Create `Pages.fsx` to check which page contains a row when each page displays 20 rows.

```fsharp
#r "Hegel/bin/Release/net8.0/Hegel.dll"
open System
open Hegel.FSharp

let pageOf row = (row - 1) / 20 + 1

let containsRow (tc: TestCase) =
    // Reuse this row when checking the page that should contain it.
    let row = tc.Draw(Gen.int.Min(1).Max(500), "row")
    let page = pageOf row
    if row <= (page - 1) * 20 || row > page * 20 then
        failwithf "Row %d missing from page %d" row page

let settings = Settings(Seed = Nullable 42UL, TestCases = 80L)
Hegel.test(settings, containsRow) |> ignore
printfn "Pages passed"
```

```sh
dotnet fsi Pages.fsx
```

`Pages passed` means the row falls between the first and last row of its calculated page. Remove the final `+ 1` from `pageOf` and row 1 lands on page 0.

## What could still pass?

The inequalities identify a unique page for every positive row. Row zero is outside that domain. Decide whether callers should get an error there and cover it in a separate example.

## Repeat a failure

Keep `Nullable 42UL` and `80L` unchanged to repeat the search. For one failing input use `let run = Hegel.run(settings, containsRow)`. After a failure, create `Settings(ReproduceFailure = [|run.Failures[0].ReproduceBlob|])` and call `Hegel.test` with those settings and the same function. A saved input requires compatible draws.
