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

let private floatWire (x:float) =
    let bits = BitConverter.DoubleToUInt64Bits x
    if not (Double.IsFinite x) || bits=(1UL <<< 63) then
        box [|box "float"; wire (bigint bits)|]
    else
        let value = x.ToString("R",Globalization.CultureInfo.InvariantCulture)
        let token = if value.IndexOfAny([|'.';'E';'e'|])<0 then value+".0" else value
        box (JsonNode.Parse token)

let rec private node (choice:Node) =
    let make t value constraints =
        dict ["type",box t; "value",value; "was_forced",box choice.Forced; "constraints",constraints]
    match choice.Value,choice.Constraint with
    | Clone _,Child(children,spans) -> make "clone" (box (Array.map node children)) (box {| spans=spans |})
    | Bit b,Probability p ->
        let value = if p=0. then "0.0" elif p=1. then "1.0" else JsonSerializer.Serialize p
        make "boolean" (box b) (box {|p=JsonNode.Parse value|})
    | FloatBits b,FloatBounds(lo,hi,nan,inf,snm) ->
        let limits = {| min_value=floatWire lo; max_value=floatWire hi; allow_nan=nan
                        allow_infinity=inf; smallest_nonzero_magnitude=floatWire snm |}
        make "float" (floatWire (BitConverter.UInt64BitsToDouble b)) (box limits)
    | Bytes xs,BinarySize(lo,hi) ->
        make "bytes" (box [|"bytes";Convert.ToBase64String xs|]) (box {|min_size=lo;max_size=hi|})
    | Text s,TextSize(lo,hi,intervals) ->
        make "string" (box s) (box {|min_size=lo;max_size=hi;intervals=intervals|})
    | Number n,Bounds(lo,hi) ->
        let limits = {| min_value=wire lo; max_value=wire hi; weights=(null:obj); shrink_towards=0 |}
        make "integer" (wire n) (box limits)
    | _ -> failwith "Invalid node"

let draws (pairs:(string*obj)[]) =
    let rec encode (x:obj) =
        match x with
        | :? (byte[]) as data -> box [|"bytes";Convert.ToBase64String data|]
        | :? bigint as n -> wire n
        | :? (bigint list) as xs -> box (List.map wire xs)
        | :? (obj[]) as xs when x.GetType() = typeof<obj[]> -> box (Array.map encode xs)
        | _ -> x
    pairs |> Array.map (snd >> encode)

let private boxed (g:Generator<'T>) = Generator<obj>(g.Label,fun tc -> box (g.Generate tc))

let rec private compile (p:JsonNode) : Generator<obj> =
    let kind = p["kind"].GetValue<string>()
    let num (key:string) = number p[key]
    let size (key:string) = if isNull p[key] then 0 else p[key].GetValue<int>()
    let low,high = size "minimum",size "maximum"
    let ints () = IntegerGenerator<bigint>(id,id,num "lo",num "hi")
    let integer (g:Generator<bigint>) = Generator(g.Label,fun tc -> wire (g.Generate tc))
    match kind with
    | "float" ->
        let bound (key:string) = if isNull p[key] then None else Some (p[key].GetValue<float>())
        let opts = Floats.defaults (size "width"=32)
        let excluded (key:string) = not (isNull p[key]) && p[key].GetValue<bool>()
        let draw = Floats.create {opts with Low=bound "lo"; High=bound "hi";
                                            OpenLow=excluded "lo_open"; OpenHigh=excluded "hi_open"}
        Generator("float",fun tc ->
            let value = BitConverter.DoubleToUInt64Bits(draw tc)
            box [|"f64";value.ToString("x16")|])
    | "binary" -> boxed (Gen.bytes.MinSize(low).MaxSize(high))
    | "characters" ->
        let field (k:string) = p[k].GetValue<string>()
        boxed (Gen.string.MinSize(1).MaxSize(1).Codec(field "codec")
                   .Codepoints(size "min_codepoint",size "max_codepoint")
                   .IncludeCharacters(field "include_characters")
                   .ExcludeCharacters(field "exclude_characters"))
    | "text" ->
        let g = Gen.string.MinSize(low).MaxSize(high)
        if isNull p["alphabet"] then boxed g
        elif p["alphabet"].GetValue<string>()="" && low=0 then boxed (Gen.constant "")
        else boxed (g.Alphabet(p["alphabet"].GetValue<string>()))
    | "tree" ->
        let extend (child:Generator<obj>) =
            Generator("tuple:recursive,recursive",fun tc -> box [|child.Generate tc;child.Generate tc|])
        let tree = Gen.recursive (integer (ints())) extend
        tree.MaxDepth(size "depth").MaxLeaves(size "leaves") :> Generator<obj>
    | "ipv4" ->
        if isNull p["base"] then boxed (Gen.ipAddress.V4())
        else Generator("ipv4",fun tc -> box (Addresses.ipv4 tc (Some (num "base",size "prefix"))))
    | "ipv6" ->
        Generator("ipv6",fun tc ->
            if p["mixed"].GetValue<bool>() && tc.RawInteger(0I,1I)=0I then box (Addresses.ipv4 tc None)
            else box (Convert.ToHexString(Addresses.ipv6 tc).ToLowerInvariant()))
    | "uuid" ->
        let version = size "version"
        let guid = if version=0 then Gen.guid else Gen.guid.Version version
        Generator("optional-uuid",fun tc ->
            let nil = p["allow_nil"].GetValue<bool>() && tc.Boolean(0.1,None,false)
            let value = if nil then Guid.Empty else guid.Generate tc
            box (value.ToString("N")))
    | "boolean" -> boxed Gen.bool
    | "weighted" -> boxed (Gen.weightedBool (p["p"].GetValue<float>()))
    | "integer" -> integer (ints())
    | "affine" -> ints() |> Gen.map (fun x -> x*num "scale"+num "offset") |> integer
    | "sample" -> Gen.item (p["values"].AsArray()) |> boxed
    | "constant" -> Gen.constant p["value"] |> boxed
    | "branch" | "tuple" ->
        let parts = p["parts"].AsArray() |> Seq.map compile |> Seq.toArray
        if kind="branch" then Gen.oneOf parts
        else
            let label = "tuple:" + (parts |> Seq.map _.Label |> String.concat ",")
            Generator(label,fun tc -> box (parts |> Array.map (fun g -> g.Generate tc)))
    | "list" | "sequence" | "unique" ->
        let child = if kind="sequence" then compile p["element"] else integer (ints())
        let xs = (Gen.array child).MinSize(low).MaxSize(high)
        boxed (if kind="unique" then xs.Unique() else xs)
    | "set" ->
        let xs = (Gen.set (ints())).MinSize(low).MaxSize(high)
        xs |> Gen.map (fun values -> [|box "set";box (values |> Seq.map wire |> Seq.toArray)|]) |> boxed
    | "dict" | "permutation" | "subsequence" ->
        let values = p["values"].AsArray()
        Generator(kind,fun tc ->
            let remaining = ResizeArray<int>(seq {0..values.Count-1})
            let selected = ResizeArray<int>()
            let entries = Collections.Generic.Dictionary<string,bool>()
            while remaining.Count>0 && (kind="permutation" || tc.More(low,high,selected.Count,false)) do
                let i = int (tc.Integer(0I,bigint (remaining.Count-1)))
                let k = remaining[i]
                remaining.RemoveAt i
                selected.Add k
                if kind="dict" then entries.Add(values[k].GetValue<string>(),Gen.bool.Generate tc)
            if kind="dict" then box entries
            else
                if kind="subsequence" then selected.Sort()
                box (selected |> Seq.map (fun i -> values[i]) |> Seq.toArray))
    | _ -> raise (NotSupportedException kind)

let run (request:JsonNode) (budget:int) replay =
    let p = request["program"]
    let kind = p["kind"].GetValue<string>()
    let flag (key:string) = not (isNull p[key]) && p[key].GetValue<bool>()
    let num (key:string) = number p[key]
    let checkFailure value =
        if not (isNull p["fail_at"]) && value>=num "fail_at" &&
           (isNull p["fail_through"] || value<=num "fail_through") then raise Counterexample
    let mixedReplay = List.contains kind ["tuple";"tree";"ipv4";"ipv6";"uuid";"binary";"text";"characters";"float"] && Option.isSome replay
    let standalone = Option.isSome replay && string request["op"]="replay"
    let countedKind = kind="counted" || kind="counted-sum"
    if kind="counted-sum" && not standalone then
        let hi = num "hi"
        let plain = not (isNull p["shrink"]) && not (flag "shrink") && hi>=1I && hi<=10I && budget<=24
        let empty = flag "shrink" && not (isNull p["fail_at"]) && num "fail_at"=0I && hi>=0I && hi<=65I
        let unitOK = flag "shrink" && not (isNull p["fail_at"]) && num "fail_at"=1I &&
                     hi>=1I && hi<=10I && not (flag "even_only") &&
                     (isNull p["multiple_of"] || num "multiple_of"=1I)
        if isNull p["fail_at"] || budget<1 || not (plain || empty || unitOK) then
            invalidArg "program" "Unsupported total schedule"
    if standalone && (kind="list" || countedKind || kind="streams") && isNull p["fail_at"] then
        invalidArg "program" "Replay requires a predicate"
    let seed = if standalone then 0UL else uint64 (number request["seed"])
    let settings = Settings(Seed=Nullable(seed),TestCases=int64 budget,
                            Shrink=((kind<>"counted-sum" && kind<>"streams") || flag "shrink"), SuppressFilter=flag "suppress_filter",ReproduceFailure=Option.toArray replay)
    let body : TestCase -> unit =
        match kind with
        | "streams" ->
            fun tc ->
                let sources = ResizeArray<TestCase>([tc])
                let mutable total = 0I
                for item in p["steps"].AsArray() do
                    let a = item.AsArray()
                    let source = sources[a[1].GetValue<int>()]
                    match string a[0] with
                    | "clone" -> sources.Add(source.Clone())
                    | "boolean" -> if source.Draw Gen.bool then total <- total+1I
                    | "int" ->
                        let lo,hi = if a.Count=4 then number a[2],number a[3] else num "lo",num "hi"
                        total <- total + source.Draw(IntegerGenerator<bigint>(id,id,lo,hi))
                    | _ -> invalidArg "steps" "Unknown operation"
                checkFailure total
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
                checkFailure x
        | "counted" | "counted-sum" ->
            if num "lo"<>0I then invalidArg "lo" "Expected count minimum zero"
            let g = Gen.counted (int (num "hi")) (flag "sized")
            fun tc ->
                let values = tc.Draw(g)
                let n = if kind="counted-sum" then Array.sumBy (fun (x:int) -> bigint x) values else bigint values.Length
                if flag "even_only" then tc.Assume n.IsEven
                if not (isNull p["multiple_of"]) then tc.Assume (n % num "multiple_of" = 0I)
                checkFailure n
        | "list" when not (isNull p["fail_at"]) ->
            let g = IntegerGenerator<bigint>(id,id,num "lo",num "hi")
            let values = (Gen.list g).MinSize(int (num "minimum")).MaxSize(int (num "maximum"))
            fun tc -> tc.Draw values |> List.sum |> checkFailure
        | _ ->
            let g = compile p
            fun tc ->
                tc.Draw g |> ignore
                if mixedReplay then raise Counterexample
    let mutable countedDraws = [||]
    let mutable passed = false
    let mutable encoded = ""
    let trace = ResizeArray<obj>()
    let observe (o:Outcome) (phase:string) (accepted:bool option) =
        match o.Failure with Some Counterexample | None -> () | Some e -> raise e
        if not standalone && kind="counted-sum" && flag "shrink" && num "fail_at"=1I &&
           phase="generate" && o.Verdict="fail" && o.Case.Nodes[1].Value = Number 0I then
            invalidArg "program" "Unsupported first reading"
        passed <- o.Verdict="pass"
        if standalone then encoded <- o.Case.Nodes |> Array.map _.Value |> Blob.encode
        if kind="streams" then countedDraws <- draws o.Case.Draws
        if countedKind then
            countedDraws <- o.Case.Nodes |> Array.map (fun n ->
                match n.Value with Number x -> wire x | _ -> invalidOp "Non-integer count tape")
        let nodes = if phase="unreported" then null else Array.map node o.Case.Nodes
        trace.Add(box (dict [
            "phase",box phase
            "verdict",box o.Verdict
            "draws",box (if countedKind then countedDraws else draws o.Case.Draws)
            "choice_nodes",box nodes
            if accepted.IsSome then "accepted",box accepted.Value
        ]))
    let execute () = Engine.run settings body observe
    let result (report:RunReport) =
        match report.Status with
        | Passed -> box {|status="pass"|}
        | Failed ->
            let f = report.Failures[0]
            box {| status="fail"; blob=f.ReproduceBlob; draws=(if countedKind || kind="streams" then countedDraws else draws (Map.toArray f.Draws)) |}
        | Error when report.Error=Some "filter_too_much" -> box {|status="health_check"; check="filter_too_much"|}
        | _ -> box {|status="unsatisfiable"|}
    if standalone then
        // A passing replay is observable even though the public API reports
        // a vanished failure. Decoder errors must still propagate.
        try execute() |> ignore
        with DidNotReproduceException _ when (kind="list" || kind="integer" || kind="affine" || countedKind || kind="streams") &&
                                             not (isNull p["fail_at"]) && passed -> ()
        JsonNode.Parse(JsonSerializer.Serialize(dict ["event",trace[0]; "blob",box encoded]))
    else
        let outcome = execute()
        JsonNode.Parse(JsonSerializer.Serialize {|trace=trace; result=result outcome|})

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
    let mutable count,calls,replays,errors = 0,0,0,0
    for file in Directory.EnumerateFiles(path,"*.json",SearchOption.AllDirectories) do
        let corpus = JsonNode.Parse(File.ReadAllText file)
        for i,row in corpus["runs"].AsArray() |> Seq.indexed do
            let budget = (if isNull row["budget"] then corpus["settings"].["test_cases"] else row["budget"]).GetValue<int>()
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
    printfn "%d runs, %d calls, %d replays, %d differences" count calls replays errors
    if count=0 || errors>0 then 1 else 0

// Adapted from Hegel.FSharp.Tests/GenTests.fs at d5c3c738.
let tests () =
    let require condition = if not condition then failwith "Assertion failed"
    let childLimit limit (tc:TestCase) =
        let child = tc.Clone().Clone()
        if child.Draw(IntegerGenerator<bigint>(id,id,0I,100I)) >= limit then raise Counterexample
    for seed in 0UL..7UL do
        let settings = Settings(Seed=Nullable seed, TestCases=80L)
        let failure = (Hegel.run(settings, childLimit 17I)).Failures |> Array.exactlyOne
        require (unbox<bigint> failure.Draws["draw_1"] = 17I)
        let replay = Settings(ReproduceFailure=[|failure.ReproduceBlob|])
        require ((Hegel.run(replay, childLimit 17I)).Status=Failed)
        try Hegel.run(replay, childLimit 18I) |> ignore; failwith "Expected repaired case"
        with DidNotReproduceException _ -> ()
        try Hegel.run(replay, fun tc -> tc.Clone().Draw Gen.bool |> ignore) |> ignore; failwith "Wrong node"
        with DidNotReproduceException _ -> ()
    // Check draw order separately from the creation order of the clone tape.
    let paired shape threshold (tc:TestCase) =
        let child = tc.Clone()
        let left,right =
            match shape with
            | "siblings" -> tc.Clone(),child
            | "nested" -> let inner = child.Clone() in inner,inner
            | _ -> child,child
        let hi,high =
            match shape with
            | "nested" -> 100,9
            | "fixed" -> 0,1
            | _ -> 100,100
        let a = left.Draw(Gen.int.Min(0).Max(hi),"a")
        let b = right.Draw(Gen.int.Min(0).Max(high),"b")
        if a+b >= threshold then raise Counterexample
    for shape,a,b,count,accepted,interrupted in [
        "pair",0,17,82,4,46
        "siblings",17,0,129,9,82
        "nested",8,9,167,4,108
        "fixed",0,0,20,0,12
    ] do
        let seed,budget = if shape="fixed" then 0UL,1L else 42UL,32L
        let settings = Settings(Seed=Nullable seed, TestCases=budget)
        let history = ResizeArray<Outcome*bool option>()
        let report = Engine.run settings (paired shape (a+b)) (fun o _ ok -> history.Add((o,ok)))
        let failure = Array.exactlyOne report.Failures
        require (unbox<int> failure.Draws["a"]=a && unbox<int> failure.Draws["b"]=b)
        require (history.Count=count)
        require ((history |> Seq.filter (fun (_,ok) -> ok=Some true) |> Seq.length)=accepted)
        require ((history |> Seq.filter (fun (o,_) -> o.Verdict="interrupted") |> Seq.length)=interrupted)
        if shape="fixed" then
            // F214. The second coordinate still has a positive neighbour.
            let probe,ok = history[18]
            require (ok=Some false && (probe.Case.Draws |> Array.map (snd >> unbox<int>))=[|0;1|])
        let replay = Settings(ReproduceFailure=[|failure.ReproduceBlob|])
        require ((Hegel.run(replay, paired shape (a+b))).Status=Failed)
        try Hegel.run(replay, paired shape (a+b+1)) |> ignore; failwith "Expected repaired pair"
        with DidNotReproduceException _ -> ()
    // F262. A 4,096-byte body repeats A..K after 4,050 bytes.
    let prefix = 91020243411355680035258945I
    let far = [|Number (prefix + (prefix <<< 32400) + (1I <<< 32680))|]
    let encoded = Blob.encode far
    require (encoded = "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW")
    require (Blob.decode encoded = far)
    // The repeated 65,600 uses distances 5,579 and 8,171 (slots 24 and 25).
    for count, saved in [
        700, "AXic7dihFcAgFAPAQN2fqqN1sHa3wnssgMCdycXF5+tJasbbU9fwTku1Uc4yJ5+QJEmSJEmSJHddV+4PBiB47Q=="
        1024, "AXic7dmxDYBADANAB77KVIzG6ASJDdB31/jceQDXStLHRFb6HK5Uuqbs5Z28Q5IkSZIkSZIkSZIk//hd/Q91qyi4"
    ] do
        let readings = Array.init (count+1) (fun i ->
            if i=0 then Number (bigint count)
            elif i=1 || i=count then Number 65600I
            elif i<=15 then Number 1I
            else Number 128I)
        require (Blob.decode saved = readings)
        require (Blob.encode readings = saved)
    // F258. The reduced list forces eight-bit codes in a seven-bit header.
    let signed =
        [|
            -63; -1811; 6103; 428; 28664; -128; -2603; -2218;
            32766; 417; -6769; 2983; -8; 12456; 27038; -2876;
            -371; 6469; 2019; -407; -29; -20379; -24741; 335;
            -981; -32768; 20419; -571; 17403; 8989; -3263
        |] |> Array.map (bigint >> Number)
    require (Blob.encode signed = "AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw=")
    let x = 1I <<< 480
    require (Blob.encode [|Clone [|Number x; Number (x+1I)|]|] = "AXicpcwxDQBACMDA9pNf8IR/W5DgAG7oWIH/OkRy4yxkzwI8IgCa")
    let tape = "AXicY2QAAi5BBgzQwAAAA3cAnQ=="
    let request = JsonNode.Parse("""{"op":"replay","program":{"kind":"integer","lo":0,"hi":["integer","170141183460469231731687303715884105728"],"fail_at":1,"fail_through":1}}""")
    let response = run request 1 (Some tape)
    require (string response["blob"] = tape && string response["event"].["verdict"] = "pass")
    let invalidInteger blob =
        try run request 1 (Some blob) |> ignore; failwith "Invalid replay accepted"
        with DidNotReproduceException _ -> ()
    invalidInteger "AA=="
    request["program"].["multiple_of"] <- JsonValue.Create(3)
    invalidInteger tape
    require (Blob.encode [|Number ((1I <<< 511)+2I)|] = "AXicpcQxAQAACALB19FWNiM6dOCGG+I+LRVhFlkAzw==")
    for n in 0..128 do
        for period in [1;3;7;19;37;71] do
            let values = [|Bytes (Array.init n (fun i -> byte (i%period*131+254)))|]
            require (Blob.decode (Blob.encode values) = values)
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
    holds ((Gen.list Gen.int).MinSize(1).MaxSize(3)) (fun xs -> xs.Length>=1 && xs.Length<=3)
    holds ((Gen.array Gen.int).MinSize(2).MaxSize(2)) (fun xs -> xs.Length=2)
    holds ((Gen.set Gen.int).MinSize(1).MaxSize(4)) (fun xs -> xs.Count>=1 && xs.Count<=4)
    holds ((Gen.mapOf Gen.int Gen.bool).MinSize(1).MaxSize(2)) (fun m -> m.Count=1 || m.Count=2)
    holds ((Gen.list Gen.int).UniqueBy(fun x -> x%3)) (fun xs -> List.distinctBy (fun x -> x%3) xs = xs)
    let impossible = (Gen.list (Gen.constant 1)).MinSize(2).MaxSize(2).Unique()
    require (Hegel.run(settings,fun tc -> tc.Draw impossible |> ignore).Error=Some "unsatisfiable")
    let trees = Gen.recursive (Gen.constant 1) (fun child -> Gen.tuple2 child child |> Gen.map (fun (x,y) -> x+y))
    holds (trees.MaxDepth 0) ((=) 1)
    holds (trees.MaxDepth 1) (fun n -> n=1 || n=2)
    holds (trees.MaxLeaves 3) (fun n -> n>=1 && n<=3)
    try trees.MaxDepth(-1) |> ignore; failwith "Invalid depth accepted"
    with :? ArgumentException -> ()
    try trees.MaxLeaves(0) |> ignore; failwith "Invalid leaf budget accepted"
    with :? ArgumentException -> ()
    holds (Gen.bytes.MinSize(1).MaxSize(4)) (fun xs -> xs.Length>=1 && xs.Length<=4)
    holds (Gen.string.MinSize(2).MaxSize(3)) (fun s ->
        let n = s.EnumerateRunes() |> Seq.length
        n=2 || n=3)
    holds (Gen.string.Alphabet("🙂🙂").MinSize(1).MaxSize(1)) ((=) "🙂")
    holds (Gen.string.Codec("ascii")) (Seq.forall (fun c -> int c<128))
    holds Gen.char (Char.IsSurrogate >> not)
    holds (Gen.float.MinExclusive(0.).MaxExclusive(1.)) (fun n -> n>0. && n<1.)
    holds (Gen.float32.Min(1.f).Max(MathF.BitIncrement 1.f)) (fun n -> n=1.f || n=MathF.BitIncrement 1.f)
    holds (Gen.float32.AllowInfinity(false).AllowNan(false).AllowSubnormal(false))
        (fun n -> Single.IsFinite n && not (Single.IsSubnormal n))
    try Gen.float.AllowNan(true).Min(0.) |> ignore; failwith "Incompatible NaN setting"
    with :? ArgumentException -> ()
    holds (Gen.ipAddress.V4()) (fun x -> Net.IPAddress.Parse(x).GetAddressBytes().Length=4)
    holds (Gen.ipAddress.V6()) (fun x -> Net.IPAddress.Parse(x).GetAddressBytes().Length=16)
    require (Addresses.formatV6 (Net.IPAddress.Parse("::ffff:192.0.2.1").GetAddressBytes())="::ffff:c000:201")
    for v in 1..5 do
        holds (Gen.guid.Version v) (fun x ->
            let hex = x.ToString("N")
            hex[12]=char (48+v) && "89ab".Contains(hex[16]))
    try Gen.guid.Version(6) |> ignore; failwith "Invalid version accepted"
    with :? ArgumentException -> ()
    holds (Gen.weightedBool 0.) not
    holds (Gen.weightedBool 1.) id
    // Both tuple levels share one stream. Endpoints appear on the tape
    // without advancing it. Seed 3 distinguishes the first two words.
    let flags = JsonNode.Parse("""{"seed":3,"program":{"kind":"tuple","parts":[
        {"kind":"boolean"},{"kind":"tuple","parts":[
        {"kind":"weighted","p":1.0},{"kind":"weighted","p":0.0},{"kind":"boolean"}]}]}}""")
    let first = (run flags 1 None).["trace"].AsArray() |> Seq.exactlyOne
    require (same first["draws"] (JsonNode.Parse("[[false,[true,false,true]]]")))
    let forced = first["choice_nodes"].AsArray() |> Seq.map (fun n -> n["was_forced"].GetValue<bool>())
    require (Seq.toList forced = [false;true;true;false])
    let edge = 1I <<< 129
    holds (Gen.bigint.Min(-edge).Max(edge)) (fun n -> abs n <= edge)
    holds (Gen.bigint.Max(edge+3I).Min(edge)) (fun n -> edge<=n && n<=edge+3I)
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
    try replay failure.ReproduceBlob (fun _ -> raise Counterexample); failwith "Missed early failure"
    with Counterexample -> ()
    invalid failure.ReproduceBlob (fun tc -> tc.Draw Gen.int |> ignore)
    let prefix (tc:TestCase) =
        require (tc.Draw Gen.int = 0)
        raise Counterexample
    for blob in ["AAIAAAAAAAAEAQAAAADYAAA="; "AAIAAAAAAAAEAQAAAAAAEQA="; "AAIAAAAAAAAEAQAAAP////8="] do
        try replay blob prefix; failwith "Missed integer before unused text"
        with Counterexample -> ()
        invalid blob (fun tc ->
            tc.Draw Gen.int |> ignore
            tc.Draw Gen.string |> ignore
            raise Counterexample)
    invalid "AAIAAAAAAAAEAQAAAP///w==" prefix
    // Pinned Rust mixed tapes from properties/mixed_replay.py.
    for n,blob in [1,"AAMAAAACAAAAAAAA8D8DAQAAAAAEAQAAAEL2AQA="
                   32,"AXicxcoxDQAwCADBb6mQOiHBvxgmZgIGGLnktxfg0lzlM3s1WZzVEvEfKJw="] do
        let mixedTape (tc:TestCase) =
            require (tc.Draw(Gen.float32.Min(0.5f).Max(1.5f))=1.f)
            require (tc.Draw(Gen.bytes.MinSize(n).MaxSize(n))=Array.zeroCreate<byte> n)
            require (tc.Draw(Gen.string.Alphabet("🙂").MinSize(n).MaxSize(n))=String.replicate n "🙂")
            raise Counterexample
        try replay blob mixedTape; failwith "Missed mixed replay"
        with Counterexample -> ()
        let data = Convert.FromBase64String blob
        invalid (Convert.ToBase64String(data[..data.Length-2])) mixedTape
    let originals = ResizeArray<byte>()
    let mixed (tc:TestCase) =
        let data = tc.Draw(Gen.bytes.MinSize(1).MaxSize(1))
        originals.Add(data[0])
        data[0] <- data[0] ^^^ 255uy
        require (tc.Draw(Gen.string.Alphabet("🙂").MinSize(1).MaxSize(1))="🙂")
        raise Counterexample
    let mixedFailure = Hegel.run(settings,mixed).Failures |> Array.exactlyOne
    try replay mixedFailure.ReproduceBlob mixed; failwith "Missed mixed failure"
    with Counterexample -> ()
    require (originals.ToArray()=[|0uy;0uy;0uy|])
    invalid mixedFailure.ReproduceBlob (fun tc -> tc.Draw Gen.string |> ignore)
    let values = (Gen.list (Gen.int.Min(0).Max(9))).MaxSize(3)
    let sum (tc:TestCase) =
        if List.sum (tc.Draw(values,"xs")) >= 9 then raise Counterexample
    let trials = ResizeArray<Outcome>()
    let sumSettings = Settings(Seed=Nullable 18121792426341327168UL,TestCases=1L)
    let reduced = Engine.run sumSettings sum (fun o _ _ -> trials.Add o)
    let witness = Array.exactlyOne reduced.Failures
    require (unbox<int list> witness.Draws["xs"] = [9])
    require (witness.ReproduceBlob="AAMAAAABAQAKAQAAAAkBAA==")
    require (trials.Count=94 && trials[29].Verdict="interrupted" && trials[29].Case.Draws.Length=0)
    try replay witness.ReproduceBlob sum; failwith "Missed list failure"
    with Counterexample -> ()
    // F220. Overwrite forced markers but keep ordinary slots strict.
    let marked = (Gen.list (Gen.int.Min(0).Max(1))).MinSize(1).MaxSize(2)
    let markedSum (tc:TestCase) =
        if List.sum (tc.Draw(marked,"xs")) >= 1 then raise Counterexample
    let one = Number 1I
    for tape in [[|Bit false;one;Bit true;one|]; [|one;one;Bit true;one;Bit true|]] do
        let options = Settings(ReproduceFailure=[|Blob.encode tape|])
        let failure = Hegel.run(options,markedSum).Failures |> Array.exactlyOne
        require (unbox<int list> failure.Draws["xs"] = [1;1])
    for tape in [[|Bit false;one|]; [|Bit false;one;one|]; [|Bit false;Bit true;Bit false|]] do
        invalid (Blob.encode tape) markedSum
    let required = (Gen.list (Gen.int.Min(0).Max(2))).MinSize(3).MaxSize(4)
    for threshold in [1;2] do
        let requiredSum (tc:TestCase) =
            if List.sum (tc.Draw(required,"xs")) >= threshold then raise Counterexample
        let history = ResizeArray<Outcome*string*bool option>()
        let options = Settings(Seed=Nullable 1451875UL,TestCases=1L)
        let report = Engine.run options requiredSum (fun o phase accepted -> history.Add((o,phase,accepted)))
        let failure = Array.exactlyOne report.Failures
        require (unbox<int list> failure.Draws["xs"] = [0;0;threshold])
        for i in 36..38 do
            let attempt,phase,accepted = history[i]
            require (phase="shrink" && accepted=Some false && attempt.Verdict="interrupted")
            require (attempt.Case.Draws.Length=0)
            let choices = Array.map (fun (n:Node) -> n.Value) attempt.Case.Nodes
            require (choices=[|Bit true;Number 0I;Bit true;Number 2I;Bit true|])
        try replay failure.ReproduceBlob requiredSum; failwith "Missed required list failure"
        with Counterexample -> ()
    // Deletion changes the relative priority of the next two passes.
    let triples = (Gen.list (Gen.int.Min(0).Max(3))).MinSize(3).MaxSize(5)
    let tripleSum threshold (tc:TestCase) =
        if List.sum (tc.Draw(triples,"xs")) >= threshold then raise Counterexample
    let order = ResizeArray<Outcome*bool option>()
    let orderSettings = Settings(Seed=Nullable 1451900UL,TestCases=3L)
    let ordered = Engine.run orderSettings (tripleSum 9) (fun o _ a -> order.Add((o,a)))
    let tripleFailure = Array.exactlyOne ordered.Failures
    require (order.Count=198 && snd order[130]=Some true)
    let probes = [[3;0;3];[3;1;3];[3;3;0];[3;3;1];[3;3;2];[1;1;1]]
    probes |> List.iteri (fun i expected ->
        let attempt,_ = order[131+i]
        require (unbox<int list> (snd attempt.Case.Draws[0]) = expected))
    try replay tripleFailure.ReproduceBlob (tripleSum 9); failwith "Missed triple failure"
    with Counterexample -> ()
    invalid tripleFailure.ReproduceBlob (tripleSum 10)
    holds (Gen.counted 65 true) (fun xs ->
        xs.Length<=65 && Array.forall (fun x -> x>=0 && x*xs.Length<=65) xs)
    let countThreshold minimum (tc:TestCase) =
        let values = tc.Draw(Gen.counted 6 true,"values")
        tc.Assume(values.Length%3=0)
        if values.Length>=minimum then raise Counterexample
    let countSettings = Settings(Seed=Nullable 55UL,TestCases=32L)
    let counted = Hegel.run(countSettings,countThreshold 1).Failures |> Array.exactlyOne
    require (unbox<int[]> counted.Draws["values"] = [|0;0;0|])
    try replay counted.ReproduceBlob (countThreshold 1); failwith "Missed counted failure"
    with Counterexample -> ()
    invalid counted.ReproduceBlob (countThreshold 4)
    let pairBlob = "AXicY2YAAi5GIMEEoRghlCIAAlUASQ=="
    let countedPair high (tc:TestCase) =
        if tc.Draw(Gen.counted high true) = [|1;33|] then raise Counterexample
    for high in [66; Int32.MaxValue] do
        try replay pairBlob (countedPair high); failwith "Missed pair"
        with Counterexample -> ()
    let meter = JsonNode.Parse("""{"seed":275,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"fail_at":13}}""")
    let trip = run meter 1 None
    require (trip["trace"].AsArray().Count = 6 && (trip["result"]["draws"]).ToJsonString() = "[3,7,3,3]")
    meter["program"]["sized"] <- JsonValue.Create(true)
    let shared = run meter 1 None
    require (string (shared["result"]["status"]) = "pass")
    let unitMeter = JsonNode.Parse("""{"seed":38,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":true,"fail_at":1}}""")
    let unitTrip = run unitMeter 1 None
    require ((unitTrip["result"]["draws"]).ToJsonString() = "[1,1]")
    unitMeter["seed"] <- JsonValue.Create(275)
    let lowerTrip = run unitMeter 1 None
    require ((lowerTrip["result"]["draws"]).ToJsonString() = "[1,1]")
    let emptyMeter = JsonNode.Parse("""{"seed":275,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":true,"fail_at":0,"multiple_of":13}}""")
    let shrunk = run emptyMeter 1 None
    require ((shrunk["result"]["draws"]).ToJsonString() = "[0]")
    let total = JsonNode.Parse("""{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":66,"sized":true,"fail_at":34,"fail_through":34,"multiple_of":17}}""")
    let replayed = run total 1 (Some pairBlob)
    require (string (replayed["event"]["verdict"]) = "fail")
    require ((replayed["event"]["draws"]).ToJsonString() = "[2,1,33]")
    invalid pairBlob (countedPair 65)
    invalid "AAEAAAAACgQAAAD///9/" (countedPair Int32.MaxValue)
    try Hegel.run(Settings(),countedPair 66) |> ignore; failwith "Allowed oversized generation"
    with :? ArgumentException -> ()
    // F175. Equal elements shrink together before count zero is accepted.
    let accepted = ResizeArray<int[]>()
    let mutable calls = 0
    let repeated (tc:TestCase) =
        calls <- calls+1
        tc.Draw(Gen.counted 11 false) |> ignore
        raise Counterexample
    let collect (o:Outcome) _ improvement =
        if improvement=Some true then accepted.Add(unbox<int[]> (snd o.Case.Draws[0]))
    Engine.run (Settings(Seed=Nullable 16UL,TestCases=1L)) repeated collect |> ignore
    require (calls=74)
    require (Seq.toList accepted = [
        [|0;3;3;1;1;3;4;6;0;8;7|]
        [|0;0;0;1;1;0;4;6;0;8;7|]
        [|0;0;0;0;0;0;4;6;0;8;7|]
        [||] ])
    let pair = (Gen.list (Gen.int.Min(0).Max(9))).MinSize(2).MaxSize(2)
    // F218. The final pair alone cannot detect reordered interruptions.
    let pairOrder = ResizeArray<Outcome>()
    let pairOptions = Settings(Seed=Nullable 8802065995614469676UL,TestCases=3L)
    let sortedPair (tc:TestCase) =
        if List.sum (tc.Draw(pair,"pair")) >= 7 then raise Counterexample
    let sortedReport = Engine.run pairOptions sortedPair (fun o _ _ -> pairOrder.Add o)
    let sortedFailure = Array.exactlyOne sortedReport.Failures
    require (unbox<int list> sortedFailure.Draws["pair"] = [0;7])
    require (pairOrder.Count=37)
    require (unbox<int list> (snd pairOrder[33].Case.Draws[0]) = [0;1])
    for i in 34..35 do
        require (pairOrder[i].Verdict="interrupted")
        require (Array.map (fun (n:Node) -> n.Value) pairOrder[i].Case.Nodes = [|Number 7I|])
    // Exercise the worker's bounded sum through generation, shrinking and replay.
    let window = JsonNode.Parse """{"seed":9,"program":{"kind":"list","lo":0,"hi":9,
        "minimum":2,"maximum":2,"fail_at":7,"fail_through":9}}"""
    let bounded = run window 16 None
    let attempts = bounded["trace"].AsArray()
    require (attempts.Count=31)
    require (same attempts[1].["draws"] (JsonNode.Parse "[[8,3]]") && string attempts[1].["verdict"]="pass")
    require (same attempts[7].["draws"] (JsonNode.Parse "[[7,2]]") && string attempts[7].["verdict"]="fail")
    require (same bounded["result"].["draws"] (JsonNode.Parse "[[0,7]]"))
    let blob = bounded["result"].["blob"].GetValue<string>()
    window["op"] <- JsonValue.Create "replay"
    for low,high,verdict in [(7,7,"fail"); (6,7,"fail"); (5,6,"pass"); (8,9,"pass")] do
        window["program"].["fail_at"] <- JsonValue.Create low
        window["program"].["fail_through"] <- JsonValue.Create high
        let replayed = run window 16 (Some blob)
        require (string replayed["event"].["verdict"]=verdict && string replayed["blob"]=blob)
    let pairSum (tc:TestCase) =
        if List.sum (tc.Draw(pair,"pair")) >= 12 then raise Counterexample
    for seed in 1UL..16UL do
        let options = Settings(Seed=Nullable seed,TestCases=128L)
        let outcome = Engine.run options pairSum (fun _ _ _ -> ())
        let failure = Array.exactlyOne outcome.Failures
        require (unbox<int list> failure.Draws["pair"] = [3;9])
        require (failure.ReproduceBlob="AAIAAAAACgEAAAADAAoBAAAACQ==")
        try replay failure.ReproduceBlob pairSum; failwith "Missed pair failure"
        with Counterexample -> ()
    invalid witness.ReproduceBlob (fun tc -> tc.Draw((Gen.list Gen.bool).MaxSize(3)) |> ignore)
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
                let replay =
                    match Option.ofObj req["op"] |> Option.map string with
                    | None | Some "run" -> None
                    | Some "replay" when List.contains (string (req["program"]["kind"])) ["tuple";"tree";"ipv4";"ipv6";"uuid";"binary";"text";"characters";"float";"list";"integer";"affine";"counted";"counted-sum";"streams"] -> Some (req["blob"].GetValue<string>())
                    | _ -> invalidArg "op" "Unsupported operation"
                Console.WriteLine((run req budget replay).ToJsonString())
            with e -> Console.WriteLine(JsonSerializer.Serialize {|error=e.Message|})
            line <- Console.ReadLine()
        0
    | _ -> 2
