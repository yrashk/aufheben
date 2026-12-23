namespace Hegel.FSharp

open System
open System.IO
open System.Collections.Generic
open System.Numerics

exception DidNotReproduceException of string
exception internal Rejected
exception internal Interrupted
type internal InvalidCountMaximum() =
    inherit ArgumentException("Generation supports a count maximum through 65", "maximum")

type internal Constraint =
    | Probability of float
    | Bounds of bigint * bigint
    | FloatBounds of float * float * bool * bool * float
    | BinarySize of int * int
    | TextSize of int * int * int[][]
    | Child of Node[] * obj[][]
and internal Node = { Value:Value; Constraint:Constraint; Forced:bool }

module internal Blob =
    let private raw (values:Value[]) =
        use stream = new MemoryStream()
        use w = new BinaryWriter(stream)
        w.Write(0uy)
        let rec write (values:Value[]) =
            w.Write(values.Length)
            for v in values do
                match v with
                | NonScalarText -> invalidArg "values" "Cannot generate non-scalar text"
                | Clone child -> w.Write(5uy); write child
                | Bit b -> w.Write(1uy); w.Write(b)
                | FloatBits bits -> w.Write(2uy); w.Write(bits)
                | Bytes xs ->
                    w.Write(3uy)
                    w.Write(xs.Length)
                    w.Write(xs)
                | Text s ->
                    let scalars = s.EnumerateRunes() |> Seq.toArray
                    w.Write(4uy)
                    w.Write(scalars.Length)
                    for cp in scalars do w.Write(cp.Value)
                | Number n ->
                    let data = n.ToByteArray()
                    w.Write(0uy)
                    w.Write(10uy)
                    w.Write(data.Length)
                    w.Write(data)
        write values
        stream.ToArray()

    let encode values =
        let data = raw values
        match (if data.Length - 1 <= 4096 then ShortDeflate.pack data else None) with
        | Some result -> Convert.ToBase64String(result)
        | None when data.Length-1 > (64 <<< 20) -> Convert.ToBase64String(data)
        | None ->
            use packed = new MemoryStream()
            packed.WriteByte(1uy)
            do
                use z = new Compression.ZLibStream(packed,Compression.CompressionLevel.Optimal,true)
                z.Write(data,1,data.Length-1)
            Convert.ToBase64String(if packed.Length < int64 data.Length then packed.ToArray() else data)


    // Fail if zlib needs more input before validating the first stream.
    type private CompressedInput(data:byte[]) =
        inherit MemoryStream(data,1,data.Length-1)
        override stream.Read(buffer:byte[],offset,count) =
            if count>0 && stream.Position=stream.Length then raise (EndOfStreamException())
            base.Read(buffer,offset,count)
        override stream.Read(buffer:Span<byte>) =
            if not buffer.IsEmpty && stream.Position=stream.Length then raise (EndOfStreamException())
            base.Read(buffer)

    let private inflate (data:byte[]) =
        if data.Length<7 then raise (DidNotReproduceException "Truncated compressed tape")
        use input = new CompressedInput(data)
        use zlib = new Compression.ZLibStream(input,Compression.CompressionMode.Decompress)
        use output = new MemoryStream()
        output.WriteByte(0uy)
        let buffer = Array.zeroCreate<byte> 8192
        let mutable n = zlib.Read(buffer,0,buffer.Length)
        while n>0 do
            if output.Length+int64 n>16777216L then
                raise (DidNotReproduceException "Expanded tape exceeds 16 MiB")
            output.Write(buffer,0,n)
            n <- zlib.Read(buffer,0,buffer.Length)
        output.ToArray()

    let decode (blob:string) =
        let invalid () = raise (DidNotReproduceException "Invalid tape")
        try
            let input = Convert.FromBase64String(blob)
            if input.Length=0 || Convert.ToBase64String(input)<>blob then invalid()
            let data = if input[0]=1uy then inflate input else input
            use stream = new MemoryStream(data)
            use r = new BinaryReader(stream)
            if r.ReadByte() <> 0uy then invalid()
            let rec records depth =
                if depth > 100 then invalid()
                let count = r.ReadInt32()
                if count<0 || count>data.Length/2 then invalid()
                Array.init count (fun _ ->
                    match r.ReadByte(),r.ReadByte() with
                    | 5uy,_ ->
                        stream.Position <- stream.Position-1L
                        Clone (records (depth+1))
                    | 2uy,_ ->
                        stream.Position <- stream.Position-1L
                        FloatBits (r.ReadUInt64())
                    | 1uy,b -> Bit (b<>0uy)
                    | (3uy | 4uy) as tag,_ ->
                        stream.Position <- stream.Position-1L
                        let n = r.ReadInt32()
                        let width = if tag=3uy then 1L else 4L
                        if n<0 || width*int64 n>stream.Length-stream.Position then invalid()
                        if tag=3uy then Bytes (r.ReadBytes n)
                        else
                            let sb = System.Text.StringBuilder()
                            // An unused record needs all its words, but only a draw
                            // needs them to form a valid string.
                            let mutable valid = true
                            for _ in 1..n do
                                let cp = r.ReadInt32()
                                if not (System.Text.Rune.IsValid cp) then valid <- false
                                if valid then sb.Append(Char.ConvertFromUtf32 cp) |> ignore
                            if valid then Text (sb.ToString()) else NonScalarText
                    | 0uy,sub when sub <= 10uy ->
                        let n = if sub = 10uy then r.ReadInt32() else 1 <<< (int sub % 5)
                        if n < 0 || int64 n > stream.Length-stream.Position then invalid()
                        Number (BigInteger(ReadOnlySpan<byte>(r.ReadBytes n), sub >= 5uy && sub < 10uy, false))
                    | _ -> invalid())
            records 0
        with
        | :? FormatException | :? InvalidDataException | :? EndOfStreamException -> invalid()

type TestCase internal (rng:Hegel.FSharp.Stream option,tape:Value[] option,
                        ?shared:ResizeArray<string*obj>, ?level:int, ?replay:bool) =
    let replaying = defaultArg replay false
    let depth = defaultArg level 0
    let children = Dictionary<int,TestCase>()
    let childSpans = ResizeArray<obj[]>()
    let nodes = ResizeArray<Node>()
    let draws = defaultArg shared (ResizeArray<string*obj>())
    let spans = Dictionary<string,ResizeArray<int*int>>()
    let strict = tape.IsSome && rng.IsNone
    let mutable closed = false
    let check () = if closed then invalidOp "Closed test case"
    let choose constraints forced valid repair sample =
        let value =
            match tape with
            // Explicit replay supplies forced decisions even at end-of-tape.
            // A shrink trial must still validate every proposed slot.
            | _ when replaying && forced -> sample()
            | Some xs when nodes.Count < xs.Length && valid xs[nodes.Count] -> xs[nodes.Count]
            | Some _ when strict -> raise (DidNotReproduceException "Invalid choice")
            | Some xs when nodes.Count < xs.Length -> repair xs[nodes.Count]
            | _ -> sample()
        nodes.Add { Value=value; Constraint=constraints; Forced=forced }
        value
    member internal _.Span<'T>(label:string, body:unit -> 'T) : 'T =
        let group =
            match spans.TryGetValue label with
            | true,g -> g
            | _ ->
                let g = ResizeArray()
                spans.Add(label,g)
                g
        let slot,start = group.Count,nodes.Count
        group.Add(start,start)
        let tag =
            match label with
            | "integer" -> "12151622342271564127"
            | "int" -> "4292566895643532246"
            | "boolean" -> "11831254163728645249"
            | "bool" -> "14264759746430117512"
            | _ -> ""
        let track = depth>0 && tag<>""
        let idx = childSpans.Count
        if track then childSpans.Add [|box tag; box start; box start; box false|]
        try body()
        finally
            group[slot] <- start,nodes.Count
            if track then childSpans[idx][2] <- box nodes.Count

    /// Keep each child's cursor independent, while draws follow callback order.
    member _.Clone() =
        check()
        if depth>=100 then invalidOp "Clone depth exceeded"
        let prefix =
            match tape |> Option.bind (Array.tryItem nodes.Count) with
            | Some (Clone xs) -> Some xs
            | _ when strict -> raise (DidNotReproduceException "Expected child stream")
            | _ -> None
        let child = TestCase(Option.map (fun (r:Hegel.FSharp.Stream) -> r.Child()) rng,prefix,draws,depth+1,replaying)
        children[nodes.Count] <- child
        nodes.Add { Value=Clone [||]; Constraint=Child([||],[||]); Forced=false }
        child

    member internal _.ChildSpans = childSpans.ToArray()
    member internal _.Nodes : Node[] =
        nodes |> Seq.mapi (fun i n ->
            match children.TryGetValue i with
            | false,_ -> n
            | true,child ->
                let contents = child.Nodes
                {n with Value=Clone(Array.map _.Value contents); Constraint=Child(contents,child.ChildSpans)})
        |> Seq.toArray

    // Sample lazily. Every yielded proposal consumes a child stream before
    // the next proposal is chosen, and can add another tape to seen.
    member internal tc.Proposals(stream:Hegel.FSharp.Stream, seen:HashSet<string>) = seq {
        let groups =
            spans.Values
            |> Seq.map (Seq.distinct >> Seq.sort >> Seq.toArray)
            |> Seq.filter (fun g -> g.Length > 1)
            |> Seq.toArray
        if groups.Length>0 then
            let xs = tc.Nodes |> Array.map _.Value
            for _ in 1..5 do
                let group = groups[stream.Index groups.Length]
                let i = stream.Index group.Length
                let k = stream.Index(group.Length-1)
                let j = if k>=i then k+1 else k
                let a,b = group[min i j]
                let c,d = group[max i j]
                if a<b && c<d && nodes[a].Constraint = nodes[c].Constraint then
                    let proposal =
                        if d<=b then Array.append xs[..c-1] xs[a..]
                        else
                            let source = if stream.Word() >>> 63 <> 0UL then xs[a..b-1] else xs[c..d-1]
                            Array.concat [xs[..a-1]; source; xs[b..c-1]; source; xs[d..]]
                    if not (seen.Contains(Blob.encode proposal)) then yield proposal
    }
    member internal _.ReplayRemaining =
        if replaying then Some(tape.Value.Length - nodes.Count) else None
    member val internal Counted : (int*bool) option = None with get,set
    member val internal ListMinimum = 0 with get,set
    member val internal ListLimit = 0 with get,set
    member internal _.Draws = draws.ToArray()
    member internal _.Close(replay) =
        closed <- true
        for child in children.Values do child.Close(true)
        if not replay && strict && tape |> Option.exists (fun xs -> nodes.Count <> xs.Length) then
            raise (DidNotReproduceException "Unused choices")
    member _.Reject() = check(); raise Rejected
    member tc.Assume(ok) = check(); if not ok then tc.Reject()
    member tc.Draw<'T>(g:Generator<'T>, ?label:string) : 'T =
        check()
        let x = g.Generate tc
        draws.Add(defaultArg label $"draw_{draws.Count+1}",box x)
        x
    member internal _.Sized(constraints,valid,sample) =
        choose constraints false valid (fun _ -> sample rng) (fun () -> sample rng)

    member internal _.Boolean(p,forced:bool option,collection) =
        let valid = function Bit b -> forced.IsNone || forced=Some b | _ -> false
        let repair x = Bit (defaultArg forced (x<>Bit false))
        let sample () =
            match forced,rng with
            | Some b,_ -> Bit b
            | _,None -> Bit false
            | _,Some r when collection ->
                let cutoff = Math.Clamp(int (256.*(1.-p)),1,255)
                Bit ((r.Word() &&& 255UL) >= uint64 cutoff)
            | _,Some r -> Bit (r.Word() < uint64 (Math.ScaleB(p,64)))
        match choose (Probability p) forced.IsSome valid repair sample with
        | Bit x -> x
        | _ -> invalidOp "Boolean"

    member internal tc.TargetSize(limit:int) =
        tc.Span("int",fun () ->
            let upper = bigint limit
            let valid = function Number x -> x>=2I && x<=upper | _ -> false
            let repair _ = Number (min 3I upper)
            let sample () =
                match rng with
                | Some r -> Number (bigint (r.Between(2UL,uint64 limit)))
                | None -> Number 2I
            match choose (Bounds(2I,upper)) false valid repair sample with
            | Number n -> int n
            | _ -> invalidOp "Leaf target")

    // The forced tree decision consumes a slot regardless of the supplied value.
    member internal _.ForcedTreeStop(p) =
        nodes.Add { Value=Bit false; Constraint=Probability p; Forced=true }
        false

    member internal tc.Retry(suggested,forced) =
        tc.Span("bool",fun () ->
            if forced then tc.ForcedTreeStop(0.5)
            else
                let valid = function Bit _ -> true | _ -> false
                let repair x = Bit (x<>Bit false)
                let sample () = Bit (rng.IsSome && suggested)
                match choose (Probability 0.5) false valid repair sample with
                | Bit b -> b
                | _ -> invalidOp "Retry flag")

    member internal tc.More(low:int, high:int, size:int, stop:bool) =
        if low=high then size<low
        else
            let p = 1. - 1./(2. + min (float (max low 5)) (float (high-low)/2.))
            let forced = if stop || size>=high then Some false elif size<low then Some true else None
            tc.Boolean(p,forced,true)

    member internal tc.Integer(lo,hi,?dependent:bool) =
        tc.Span("int",fun () -> tc.RawInteger(lo,hi,?dependent=dependent))

    member internal _.RawInteger(lo,hi,?dependent:bool) =
        let center = BigInteger.Clamp(0I,lo,hi)
        let valid = function Number x -> lo<=x && x<=hi | _ -> false
        let repair _ =
            Number (if defaultArg dependent false then center
                    elif center<hi then center+1I else max lo (center-1I))
        let sample () =
            match rng with
            | Some r -> Number (r.Integer(lo,hi))
            | None -> Number center
        match choose (Bounds(lo,hi)) false valid repair sample with
        | Number x -> x
        | _ -> invalidOp "Integer"

and Generator<'T> internal (label:string, generate:TestCase -> 'T) =
    member internal _.Label = label
    member internal _.Generate (tc:TestCase) : 'T = tc.Span(label,fun () -> generate tc)

type IntegerGenerator<'T> internal (convert:'T -> bigint, project:bigint -> 'T,lo,hi) =
    inherit Generator<'T>("integer",fun tc -> project (tc.Integer(lo,hi)))
    do
        if lo>hi then invalidArg "bounds" "Expected ordered integer bounds"
    member _.Min(value:'T) = IntegerGenerator(convert,project,convert value,hi)
    member _.Max(value:'T) = IntegerGenerator(convert,project,lo,convert value)

type CollectionGen<'T,'R> internal
    (element:Generator<'T>, low:int, high:int option, key:('T -> obj) option, finish:'T[] -> 'R) =
    inherit Generator<'R>((if key.IsSome then "unique:" else "list:") + element.Label,fun tc ->
        let limit = defaultArg high Int32.MaxValue
        if (low<limit || low=2) && key.IsNone && element.Label="integer" && tc.Nodes.Length=0 then
            tc.ListMinimum <- low
            tc.ListLimit <- limit
        let keys = HashSet<obj>(HashIdentity.Structural)
        let items = ResizeArray<'T>()
        let mutable rejected = 0
        let more () =
            let stop = rejected > max 3 (2*items.Count)
            if stop && items.Count<low then raise Interrupted
            tc.More(low,limit,items.Count,stop)
        while more() do
            let value = element.Generate tc
            match key with
            | Some f when not (keys.Add(f value)) -> rejected <- rejected+1
            | _ -> items.Add value
        finish (items.ToArray()))
    do
        if low<0 || Option.exists ((>) low) high then invalidArg "size" "Invalid size interval"
    member _.MinSize n = CollectionGen(element,n,high,key,finish)
    member _.MaxSize n = CollectionGen(element,low,Some n,key,finish)
    member _.Unique() = CollectionGen(element,low,high,Some box,finish)
    member _.UniqueBy f = CollectionGen(element,low,high,Some (f >> box),finish)

type ListGen<'T> = CollectionGen<'T,'T list>
type ArrayGen<'T> = CollectionGen<'T,'T[]>
type SetGen<'T when 'T:comparison> = CollectionGen<'T,Set<'T>>
type MapGen<'K,'V when 'K:comparison> = CollectionGen<'K*'V,Map<'K,'V>>

type Settings() =
    member val Shrink = true with get,set
    member val Seed = Nullable<uint64>() with get,set
    member val TestCases = 100L with get,set
    member val SuppressFilter = false with get,set
    member val ReproduceFailure : string[] = [||] with get,set

type RunStatus = Passed | Failed | Error
type Failure = { Exception:exn; ReproduceBlob:string; Draws:Map<string,obj> }
type RunReport =
    { Status:RunStatus; Failures:Failure[]; Error:string option }
    member r.Passed = r.Status=Passed

type internal Outcome = { Case:TestCase; Verdict:string; Failure:exn option }

module internal Engine =
    let run (settings:Settings) (body:TestCase -> unit) observe =
        if settings.TestCases<=0L then invalidArg "TestCases" "Positive budget required"
        let seed = if settings.Seed.HasValue then settings.Seed.Value else BitConverter.ToUInt64(Security.Cryptography.RandomNumberGenerator.GetBytes 8)
        let stream = Stream.Seed seed
        let invoke replay partial rng tape =
            let tc = TestCase(rng,tape,replay=replay)
            let result verdict failure = { Case=tc; Verdict=verdict; Failure=failure }
            try
                try body tc; result "pass" None
                with
                | Interrupted -> result "interrupted" None
                | Rejected -> result "reject" None
                | DidNotReproduceException _ when partial -> result "interrupted" None
                | DidNotReproduceException _ -> reraise()
                | :? InvalidCountMaximum -> reraise()
                | e -> result "fail" (Some e)
            finally tc.Close(replay)
        let replay blob =
            let outcome = invoke true false None (Some (Blob.decode blob))
            observe outcome "final" None
            match outcome.Failure with
            | None -> raise (DidNotReproduceException "Failure disappeared")
            | Some e ->
                let failure = { Exception=e; ReproduceBlob=blob; Draws=Map.ofArray outcome.Case.Draws }
                { Status=Failed; Failures=[|failure|]; Error=None }
        let reduce outcome =
            let nodes = outcome.Case.Nodes
            let tape = nodes |> Array.map _.Value
            let confirm count =
                for _ in 1..count do
                    let check = invoke false false None (Some tape)
                    observe check "unreported" None
                    if check.Failure.IsNone then raise (DidNotReproduceException "Unstable property")
            let evaluate xs eligible partial =
                let trial = invoke false partial None (Some xs)
                let fails = trial.Failure |> Option.exists (fun e -> e.GetType()=outcome.Failure.Value.GetType())
                observe trial "shrink" (Some (eligible && fails))
                fails
            let limit = outcome.Case.ListLimit
            let pair =
                limit=2 && outcome.Case.ListMinimum=2 && nodes.Length=2 &&
                (nodes |> Array.forall (fun node ->
                    match node.Constraint with Bounds(lo,_) -> lo=0I | _ -> false))
            let isList =
                limit>0 && tape.Length>=3 && tape.Length%2=1 &&
                (nodes |> Array.indexed |> Array.forall (fun (i,node) ->
                    if i%2=0 then node.Value=Bit (i<tape.Length-1)
                    else match node.Constraint with Bounds(lo,_) -> lo=0I | _ -> false))
            let rec descend depth (level:Node[]) =
                match level with
                | [|{Constraint=Child(child,_)}|] -> descend (depth+1) child
                | _ -> depth,level
            let depth,leaf = descend 0 nodes
            let rec wrap count xs = if count=0 then xs else wrap (count-1) [|Clone xs|]
            let reduced =
                match leaf with
                | _ when not settings.Shrink ->
                    if Array.exists (function Clone _ -> true | _ -> false) tape then confirm 4
                    tape
                | _ when outcome.Case.Counted.IsSome ->
                    let xs = tape |> Array.choose (function Number n -> Some n | _ -> None)
                    if xs.Length=tape.Length && xs.Length>0 && xs[0]=bigint (xs.Length-1) then
                        confirm 5
                        Counted.reduce stream outcome.Case.Counted.Value (Array.map int xs) evaluate
                    else tape
                | [|{Value=Number x; Constraint=Bounds(lo,hi)}|] ->
                    confirm 5
                    let attempt n eligible =
                        let coarse = depth=0 && lo=0I && x<=10I && n=0I
                        evaluate (wrap depth [|Number n|]) (eligible && not coarse) false
                    let cut level = evaluate (wrap level [||]) false true |> ignore
                    wrap depth [|Number (Scalar.reduce lo hi x attempt depth cut)|]
                | [|{Value=Number x;Constraint=Bounds(lo,hi)};
                     {Value=Number y;Constraint=Bounds(low,high)}|] when depth>0 && lo=low && (lo=0I || hi=high) ->
                    confirm 5
                    ChildShrink.pair depth wrap lo hi high x y evaluate
                | [|{Constraint=Child([|{Value=Number x;Constraint=Bounds(lo,hi)}|],_)};
                     {Constraint=Child([|{Value=Number y;Constraint=Bounds(low,high)}|],_)}|] when depth=0 ->
                    confirm 5
                    ChildShrink.siblings (lo,hi) (low,high) x y evaluate
                | _ when isList || pair ->
                    confirm 5
                    let xs = tape |> Array.choose (function Number n -> Some n | _ -> None)
                    let high = match nodes[1].Constraint with Bounds(_,hi) -> hi | _ -> invalidOp "List bounds"
                    Lists.reduce xs outcome.Case.ListMinimum limit high stream evaluate
                | _ ->
                    if Array.exists (function Clone _ -> true | _ -> false) tape then confirm 4
                    tape
            replay (Blob.encode reduced)
        let finish valid =
            if valid=0 then {Status=Error; Failures=[||]; Error=Some "unsatisfiable"}
            else {Status=Passed; Failures=[||]; Error=None}
        let seen = HashSet<string>()
        let mutable pending = Seq.empty<Value[]>.GetEnumerator()
        let rec loop valid invalid =
            let prefix = if pending.MoveNext() then Some pending.Current else None
            let rng = if valid+invalid=0 && settings.TestCases>1L then None else Some(stream.Spawn())
            let outcome = invoke false false rng prefix
            let tc = outcome.Case
            tc.Nodes |> Array.map _.Value |> Blob.encode |> seen.Add |> ignore
            observe outcome "generate" None
            if outcome.Failure.IsSome then reduce outcome
            else
                let v,i = if outcome.Verdict="pass" then valid+1,invalid else valid,invalid+1
                if prefix.IsNone && outcome.Verdict="pass" && v>=10 then
                    pending.Dispose()
                    pending <- tc.Proposals(stream,seen).GetEnumerator()
                if v<10 && i>=50 && not settings.SuppressFilter then
                    { Status=Error; Failures=[||]; Error=Some "filter_too_much" }
                elif int64 v>=settings.TestCases || i>458+100*v || outcome.Case.Nodes.Length=0 then finish v
                else loop v i
        match settings.ReproduceFailure with
        | [||] -> try loop 0 0 finally pending.Dispose()
        | [|blob|] -> replay blob
        | _ -> invalidArg "ReproduceFailure" "Only one tape is supported"

type Hegel =
    static member run(settings,body) = Engine.run settings body (fun _ _ _ -> ())
    static member run(body) = Hegel.run(Settings(),body)
    static member test(settings,body) =
        let report = Hegel.run(settings,body)
        if report.Failures.Length>0 then raise report.Failures[0].Exception
        report.Error |> Option.iter invalidOp
        report
    static member test(body) = Hegel.test(Settings(),body)
