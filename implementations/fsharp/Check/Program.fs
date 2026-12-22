open System
open System.IO
open System.Text.Json
open System.Text.Json.Nodes
open Hegel.FSharp

exception Counterexample

let number (n:JsonNode) =
    match n with
    | :? JsonArray when n[0].GetValue<string>()="integer" -> bigint.Parse(n[1].GetValue<string>())
    | _ -> bigint.Parse(n.ToString())

let wire (x:bigint) =
    if abs x < (1I <<< 63) then box (int64 x)
    else box [|"integer";string x|]

let private node (choice:Node) =
    let make t value constraints =
        dict ["type",box t; "value",value; "was_forced",box choice.Forced; "constraints",constraints]
    match choice.Value,choice.Constraint with
    | Bit b,Probability p ->
        let value = if p=0. then "0.0" elif p=1. then "1.0" else JsonSerializer.Serialize p
        make "boolean" (box b) (box {|p=JsonNode.Parse value|})
    | Number n,Bounds(lo,hi) ->
        let limits = {| min_value=wire lo; max_value=wire hi; weights=(null:obj); shrink_towards=0 |}
        make "integer" (wire n) (box limits)
    | _ -> failwith "Invalid node"

let draws (pairs:(string*obj)[]) =
    pairs |> Array.map (fun (_,x) -> match x with :? bigint as n -> wire n | _ -> x)

let run (request:JsonNode) (budget:int) replay =
    let p = request["program"]
    let kind = p["kind"].GetValue<string>()
    let flag (key:string) = not (isNull p[key]) && p[key].GetValue<bool>()
    let num (key:string) = number p[key]
    let settings = Settings(Seed=Nullable(uint64 (number request["seed"])),TestCases=int64 budget,
                            SuppressFilter=flag "suppress_filter",ReproduceFailure=Option.toArray replay)
    let body : TestCase -> unit =
        match kind with
        | "weighted" | "boolean" ->
            let g = if kind="boolean" then Gen.bool else Gen.weightedBool (p["p"].GetValue<float>())
            fun tc -> tc.Draw g |> ignore
        | "dependent" ->
            let g = IntegerGenerator<bigint>(id,id,num "lo",num "hi")
            fun tc ->
                let a,b = tc.Draw g,tc.Draw g
                let between = Generator("integer",fun c -> c.Integer(min a b,max a b,dependent=true))
                tc.Draw between |> ignore
        | "filter" ->
            let g = IntegerGenerator<bigint>(id,id,num "lo",num "hi") |> Gen.filter (fun n -> n % num "divisor" <> 0I)
            fun tc -> tc.Draw g |> ignore
        | "flatmap" ->
            let g =
                IntegerGenerator<bigint>(id,id,num "lo",num "hi")
                |> Gen.bind (fun n ->
                    Generator("flags",fun tc -> [|wire n; box (Array.init (int n) (fun _ -> Gen.bool.Generate tc))|]))
            fun tc -> tc.Draw g |> ignore
        | "integer" | "affine" ->
            let baseGen = IntegerGenerator<bigint>(id,id,num "lo",num "hi")
            let g =
                if kind="affine" then Gen.map (fun x -> x*num "scale"+num "offset") baseGen
                else baseGen :> Generator<_>
            fun tc ->
                let x = tc.Draw g
                if flag "even_only" then tc.Assume x.IsEven
                if not (isNull p["multiple_of"]) then tc.Assume (x % num "multiple_of" = 0I)
                if not (isNull p["fail_at"]) && x>=num "fail_at" &&
                   (isNull p["fail_through"] || x<=num "fail_through") then raise Counterexample
        | _ -> raise (NotSupportedException kind)
    let trace = ResizeArray<obj>()
    let observe (o:Outcome) (phase:string) (accepted:bool option) =
        match o.Failure with Some Counterexample | None -> () | Some e -> raise e
        let nodes = if phase="unreported" then null else Array.map node o.Case.Nodes
        trace.Add(box (dict [
            "phase",box phase
            "verdict",box o.Verdict
            "draws",box (draws o.Case.Draws)
            "choice_nodes",box nodes
            if accepted.IsSome then "accepted",box accepted.Value
        ]))
    let report = Engine.run settings body observe
    let result =
        match report.Status with
        | Passed -> box {|status="pass"|}
        | Failed ->
            let f = report.Failures[0]
            box {| status="fail"; blob=f.ReproduceBlob; draws=draws (Map.toArray f.Draws) |}
        | Error when report.Error=Some "filter_too_much" -> box {|status="health_check"; check="filter_too_much"|}
        | _ -> box {|status="unsatisfiable"|}
    JsonNode.Parse(JsonSerializer.Serialize {|trace=trace; result=result|})

let rec same (a:JsonNode) (b:JsonNode) =
    match a,b with
    | (:? JsonObject as x),(:? JsonObject as y) ->
        x.Count=y.Count && (x |> Seq.forall (fun pair -> y.ContainsKey(pair.Key) && same pair.Value y[pair.Key]))
    | (:? JsonArray as x),(:? JsonArray as y) ->
        x.Count=y.Count && Seq.forall2 same x y
    | _ when not (isNull a || isNull b) && a.GetValueKind()=JsonValueKind.Number && b.GetValueKind()=JsonValueKind.Number ->
        let decimalToken (n:JsonNode) = n.ToJsonString().IndexOfAny([|'.';'E';'e'|]) >= 0
        if decimalToken a && decimalToken b then
            BitConverter.DoubleToInt64Bits(a.GetValue<double>()) = BitConverter.DoubleToInt64Bits(b.GetValue<double>())
        else a.ToJsonString()=b.ToJsonString()
    | _ -> JsonNode.DeepEquals(a,b)

let verify path =
    let mutable count,calls,replays,skips,errors = 0,0,0,0,0
    for file in Directory.EnumerateFiles(path,"*.json",SearchOption.AllDirectories) do
        let corpus = JsonNode.Parse(File.ReadAllText file)
        for i,row in corpus["runs"].AsArray() |> Seq.indexed do
            let budget = (if isNull row["budget"] then corpus["settings"].["test_cases"] else row["budget"]).GetValue<int>()
            match row["program"].["kind"].GetValue<string>() with
            | "boolean" | "weighted" | "integer" | "affine" | "dependent" | "filter" | "flatmap" ->
                let actual = run row budget None
                count <- count+1
                calls <- calls+actual["trace"].AsArray().Count
                if not (same actual["trace"] row["trace"] && same actual["result"] row["result"]) then
                    errors <- errors+1
                    eprintfn "%s[%d] differs" file i
                let blob = row["result"].["blob"]
                if not (isNull blob) then
                    let replay = run row budget (Some (blob.GetValue<string>()))
                    if not (same replay["trace"].[0] (Seq.last (row["trace"].AsArray()))) then failwith $"Replay mismatch {file}[{i}]"
                    replays <- replays+1
            | _ -> skips <- skips+1
    printfn "%d runs, %d calls, %d replays, %d skipped, %d differences" count calls replays skips errors
    if count=0 || errors>0 then 1 else 0

// Adapted from Hegel.FSharp.Tests/GenTests.fs at d5c3c738.
let tests () =
    let require condition = if not condition then failwith "Assertion failed"
    let settings = Settings(Seed=Nullable 2UL,TestCases=100L)
    let holds g property =
        Hegel.test(settings,fun tc -> require (property (tc.Draw g))) |> ignore
    holds (Gen.item ["a";"b"]) (fun x -> x="a" || x="b")
    holds (Gen.oneOf [Gen.constant 1; Gen.constant 2]) (fun n -> n=1 || n=2)
    holds (Gen.int |> Gen.map (fun n -> n*2)) (fun n -> n%2=0)
    let pairs = gen {
        let! n = Gen.int.Min(1).Max(3)
        return List.replicate n n
    }
    holds pairs (fun xs -> xs.Length=xs.Head)
    holds (Gen.int |> Gen.filter (fun n -> n%2=0)) (fun n -> n%2=0)
    holds (Gen.tuple2 Gen.int Gen.int |> Gen.bind (fun (x,y) ->
        Gen.int.Min(min x y).Max(max x y) |> Gen.map (fun z -> x,y,z)))
        (fun (x,y,z) -> min x y<=z && z<=max x y)
    let blocked = Gen.constant 1 |> Gen.filter (fun _ -> false)
    require (Hegel.run(settings,fun tc -> tc.Draw blocked |> ignore).Error=Some "unsatisfiable")
    holds (Gen.weightedBool 0.) not
    holds (Gen.weightedBool 1.) id
    holds (Gen.bigint.Min(1I <<< 72)) (fun n -> n >= (1I <<< 72))
    try Gen.weightedBool nan |> ignore; failwith "Invalid probability accepted"
    with :? ArgumentException -> ()
    let threshold (tc:TestCase) =
        if tc.Draw(Gen.int.Min(-100).Max(100),"n") >= 10 then raise Counterexample
    let failure = Hegel.run(Settings(Seed=Nullable 2UL,TestCases=1L),threshold).Failures |> Array.exactlyOne
    require (unbox<int> failure.Draws["n"]=10 && failure.ReproduceBlob="AAEAAAAACgEAAAAK")
    let replay blob body = Hegel.test(Settings(ReproduceFailure=[|blob|]),body) |> ignore
    try replay failure.ReproduceBlob threshold; failwith "Missed failure"
    with Counterexample -> ()
    let invalid blob body =
        try replay blob body; failwith "Invalid replay accepted"
        with DidNotReproduceException _ -> ()
    invalid "AAAA" threshold
    invalid failure.ReproduceBlob (fun tc -> tc.Draw Gen.bool |> ignore)
    invalid failure.ReproduceBlob (fun _ -> raise Counterexample)
    invalid failure.ReproduceBlob (fun tc -> tc.Draw Gen.int |> ignore)
    require (not (same (JsonNode.Parse "1") (JsonNode.Parse "1.0")))
    require (not (same (JsonNode.Parse "false") (JsonNode.Parse "true")))
    // Exercise tiered optimization in a single long-lived process.
    let repeat = Settings(Seed=Nullable 2501919288530311054UL,TestCases=1L)
    for i in 1..5000 do
        if i%500=0 then Threading.Thread.Sleep 50
        Hegel.test(repeat,fun tc -> require (tc.Draw(Gen.int.Min(-5).Max(5)) = -4)) |> ignore
    printfn "Native checks passed"
    0

[<EntryPoint>]
let main args =
    match args with
    | [|"test"|] -> tests()
    | [|"verify";path|] -> verify path
    | [||] ->
        let mutable line = Console.ReadLine()
        while not (isNull line) do
            try
                let req = JsonNode.Parse line
                let budget = if isNull req["budget"] then 32 else req["budget"].GetValue<int>()
                Console.WriteLine((run req budget None).ToJsonString())
            with e -> Console.WriteLine(JsonSerializer.Serialize {|error=e.Message|})
            line <- Console.ReadLine()
        0
    | _ -> 2
