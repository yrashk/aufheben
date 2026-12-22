open System
open System.Text.Json
open System.Numerics
open Hegel
open Hegel.FSharp

exception Counterexample
type Event = { mutable draws: obj array; mutable verdict: string }

// JsonElement preserves integer tokens past 64 bits in either direction.
let number (n: bigint) = JsonSerializer.Deserialize<JsonElement>(string n)
let check useFSharp (request: JsonElement) =
    let p = request.GetProperty("program")
    let has (o: JsonElement) (k: string) = fst (o.TryGetProperty(k))
    let get (k: string) = p.GetProperty(k)
    let big k = BigInteger.Parse((get k).GetRawText())
    let flag k = has p k && (get k).GetBoolean()
    let blobs = if has request "blob" then [|request.GetProperty("blob").GetString()|] else [||]
    let suppression = if flag "suppress_filter" then HealthCheck.FilterTooMuch else HealthCheck.None
    let settings =
        Settings(TestCases=request.GetProperty("budget").GetInt64(),
                 Seed=Nullable(request.GetProperty("seed").GetUInt64()),
                 Derandomize=false, Database=Database.Disabled, Verbosity=Verbosity.Quiet,
                 Phases=(Phase.Generate ||| Phase.Shrink), ReportMultipleFailures=false,
                 StopOnFirstFailure=true, ReproduceFailure=blobs, SuppressHealthCheck=suppression)
    let events = ResizeArray<Event>()
    let ints lo hi =
        let gen = if useFSharp then Gen.bigint else Generators.BigIntegers()
        gen.Min(lo).Max(hi)
    let body (tc: TestCase) =
        let event = { draws=[||]; verdict="interrupted" }
        events.Add(event)
        let kind = (get "kind").GetString()
        if kind = "boolean" || kind = "weighted" then
            let gen =
                if kind = "boolean" then
                    if useFSharp then Gen.bool else Generators.Booleans()
                else
                    let weight = (get "p").GetDouble()
                    if useFSharp then Gen.weightedBool weight else Generators.WeightedBooleans(weight)
            event.draws <- [|box (tc.Draw(gen))|]
        else
            let gen = ints (big "lo") (big "hi")
            let x =
                match kind with
                | "dependent" ->
                    let a = tc.Draw(gen)
                    let b = tc.Draw(gen)
                    let c = tc.Draw(ints (min a b) (max a b))
                    event.draws <- [|box (number a); box (number b); box (number c)|]
                    a
                | "list" ->
                    let lo, hi = (get "minimum").GetInt32(), (get "maximum").GetInt32()
                    let values =
                        if useFSharp then tc.Draw((Gen.list gen).MinSize(lo).MaxSize(hi)) |> Seq.toArray
                        else tc.Draw(Generators.Lists(gen).MinSize(lo).MaxSize(hi)) |> Seq.toArray
                    event.draws <- [|box (Array.map number values)|]
                    Array.sum values
                | "integer" | "affine" ->
                    let transform v = v * big "scale" + big "offset"
                    let v =
                        if kind = "integer" then tc.Draw(gen)
                        elif useFSharp then tc.Draw(Gen.map transform gen)
                        else tc.Draw(gen.Map(Func<bigint,bigint>(transform)))
                    event.draws <- [|box (number v)|]
                    v
                | _ -> invalidArg "kind" kind
            if (flag "even_only" && not x.IsEven) || (has p "multiple_of" && x % big "multiple_of" <> 0I) then
                event.verdict <- "reject"
                tc.Assume(false)
            if has p "fail_at" && x >= big "fail_at" && (not (has p "fail_through") || x <= big "fail_through") then
                event.verdict <- "fail"
                raise Counterexample
        event.verdict <- "pass"
    let status =
        try
            if useFSharp then Hegel.test(settings, Reporter.Silent, body) |> ignore
            else Property.Test(Action<TestCase>(body), settings, Reporter.Silent) |> ignore
            "pass"
        with
        | Counterexample -> "fail"
        | :? HealthCheckFailure as e when e.HealthCheck = Nullable(HealthCheck.FilterTooMuch) -> "health_check"
        | :? UnsatisfiableException -> "unsatisfiable"
    {|trace=events; status=status|}

[<EntryPoint>]
let main args =
    let emit value = Console.WriteLine(JsonSerializer.Serialize(value))
    emit {|runtime=Environment.Version.ToString(); core=Property.EngineVersion; api=args[0]|}
    let mutable line = Console.ReadLine()
    while not (isNull line) do
        try emit (check (args[0] = "fsharp") (JsonSerializer.Deserialize<JsonElement>(line)))
        with e -> emit {|error=e.Message|}
        line <- Console.ReadLine()
    0
