namespace Hegel.FSharp

open System
open System.IO
open System.Numerics

exception DidNotReproduceException of string
exception internal Rejected

type internal Value = Bit of bool | Number of bigint
type internal Constraint = Probability of float | Bounds of bigint * bigint
type internal Node = { Value:Value; Constraint:Constraint; Forced:bool }

module internal Blob =
    let encode (values:Value[]) =
        use stream = new MemoryStream()
        use w = new BinaryWriter(stream)
        w.Write(0uy)
        w.Write(values.Length)
        for v in values do
            match v with
            | Bit b -> w.Write(1uy); w.Write(b)
            | Number n ->
                let data = n.ToByteArray()
                w.Write(0uy)
                w.Write(10uy)
                w.Write(data.Length)
                w.Write(data)
        Convert.ToBase64String(stream.ToArray())

    let decode (blob:string) =
        let invalid () = raise (DidNotReproduceException "Invalid tape")
        try
            let data = Convert.FromBase64String(blob)
            use stream = new MemoryStream(data)
            use r = new BinaryReader(stream)
            if r.ReadByte() <> 0uy then invalid()
            let count = r.ReadInt32()
            if count<0 || count>data.Length/2 then invalid()
            let values = Array.init count (fun _ ->
                match r.ReadByte(),r.ReadByte() with
                | 1uy,b when b<2uy -> Bit (b=1uy)
                | 0uy,10uy ->
                    let n = r.ReadInt32()
                    if n<1 || int64 n > stream.Length-stream.Position then invalid()
                    Number (BigInteger(r.ReadBytes n))
                | _ -> invalid())
            if encode values <> blob then invalid()
            values
        with
        | :? FormatException | :? EndOfStreamException -> invalid()

type TestCase internal (rng:Hegel.FSharp.Stream option,tape:Value[] option) =
    let nodes = ResizeArray<Node>()
    let draws = ResizeArray<string*obj>()
    let mutable closed = false
    let check () = if closed then invalidOp "Closed test case"
    let choose constraints forced valid sample =
        let value =
            match tape with
            | Some xs when nodes.Count < xs.Length && valid xs[nodes.Count] -> xs[nodes.Count]
            | Some _ -> raise (DidNotReproduceException "Invalid choice")
            | None -> sample()
        nodes.Add { Value=value; Constraint=constraints; Forced=forced }
        value
    member internal _.Nodes = nodes.ToArray()
    member internal _.Draws = draws.ToArray()
    member internal _.Close() =
        closed <- true
        if tape |> Option.exists (fun xs -> nodes.Count <> xs.Length) then
            raise (DidNotReproduceException "Unused choices")
    member _.Reject() = check(); raise Rejected
    member tc.Assume(ok) = check(); if not ok then tc.Reject()
    member tc.Draw<'T>(g:Generator<'T>, ?label:string) : 'T =
        check()
        let x = g.Generate tc
        draws.Add(defaultArg label $"draw_{draws.Count+1}",box x)
        x
    member internal _.Boolean p =
        let forced = p=0. || p=1.
        let valid = function Bit b -> not forced || b=(p=1.) | _ -> false
        let sample () = Bit (p=1. || (p>0. && rng |> Option.exists (fun r -> r.Word() < uint64 (Math.ScaleB(p,64)))))
        match choose (Probability p) forced valid sample with
        | Bit x -> x
        | _ -> invalidOp "Boolean"
    member internal _.Integer(lo,hi) =
        let valid = function Number x -> lo<=x && x<=hi | _ -> false
        let sample () =
            match rng with
            | Some r -> Number (r.Integer(lo,hi))
            | None -> Number (BigInteger.Clamp(0I,lo,hi))
        match choose (Bounds(lo,hi)) false valid sample with
        | Number x -> x
        | _ -> invalidOp "Integer"

and Generator<'T> internal (generate:TestCase -> 'T) =
    member internal _.Generate (tc:TestCase) : 'T = generate tc

type IntegerGenerator<'T> internal (convert:'T -> bigint, project:bigint -> 'T,lo,hi) =
    inherit Generator<'T>(fun tc -> project (tc.Integer(lo,hi)))
    do
        if lo>hi || lo < -(1I <<< 127) || hi >= (1I <<< 127) then invalidArg "bounds" "Expected ordered i128 bounds"
    member _.Min(value:'T) = IntegerGenerator(convert,project,convert value,hi)
    member _.Max(value:'T) = IntegerGenerator(convert,project,lo,convert value)

// API and computation expression adapted from hegeldev/hegel d5c3c738 (LICENSE.hegel).
[<RequireQualifiedAccess>]
module Gen =
    let constant value = Generator(fun _ -> value)
    let map f (g:Generator<_>) = Generator(fun tc -> f (g.Generate tc))
    let bind (f:_ -> Generator<_>) (g:Generator<_>) = Generator(fun tc -> (f (g.Generate tc)).Generate tc)
    let item values =
        let xs = Seq.toArray values
        if xs.Length=0 then invalidArg "values" "Empty sample"
        Generator(fun tc -> xs[int (tc.Integer(0I,bigint (xs.Length-1)))])
    let oneOf generators = item generators |> bind id
    let weightedBool p =
        if not (p>=0. && p<=1.) then invalidArg "p" "Probability outside [0,1]"
        Generator(fun tc -> tc.Boolean p)
    let bool = weightedBool 0.5
    let int = IntegerGenerator<int>(bigint,int,bigint Int32.MinValue,bigint Int32.MaxValue)
    let int64 = IntegerGenerator<int64>(bigint,int64,bigint Int64.MinValue,bigint Int64.MaxValue)
    let bigint = IntegerGenerator<bigint>(id,id,-(1I <<< 127),(1I <<< 127)-1I)

type GenBuilder() =
    member _.Bind(g,f) = Gen.bind f g
    member _.Return x = Gen.constant x
    member _.ReturnFrom(g:Generator<'T>) = g
    member _.BindReturn(g,f) = Gen.map f g
    member _.Delay(f:unit -> Generator<'T>) = f()

[<AutoOpen>]
module GenBuilder =
    let gen = GenBuilder()

type Settings() =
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
        let invoke rng tape =
            let tc = TestCase(rng,tape)
            let result verdict failure = { Case=tc; Verdict=verdict; Failure=failure }
            try
                try body tc; result "pass" None
                with
                | Rejected -> result "reject" None
                | DidNotReproduceException _ -> reraise()
                | e -> result "fail" (Some e)
            finally tc.Close()
        let replay blob =
            let outcome = invoke None (Some (Blob.decode blob))
            observe outcome "final" None
            match outcome.Failure with
            | None -> raise (DidNotReproduceException "Failure disappeared")
            | Some e ->
                let failure = { Exception=e; ReproduceBlob=blob; Draws=Map.ofArray outcome.Case.Draws }
                { Status=Failed; Failures=[|failure|]; Error=None }
        let reduce outcome =
            let nodes = outcome.Case.Nodes
            let tape = nodes |> Array.map _.Value
            match nodes with
            | [|{Value=Number x; Constraint=Bounds(lo,hi)}|] ->
                for _ in 1..5 do
                    let check = invoke None (Some tape)
                    observe check "unreported" None
                    if check.Failure.IsNone then raise (DidNotReproduceException "Unstable property")
                let attempt n eligible =
                    let trial = invoke None (Some [|Number n|])
                    let accept = eligible && (trial.Failure |> Option.exists (fun e -> e.GetType()=outcome.Failure.Value.GetType()))
                    observe trial "shrink" (Some accept)
                    accept
                tape[0] <- Number (Scalar.reduce lo hi x attempt)
            | _ -> ()
            replay (Blob.encode tape)
        let finish valid =
            if valid=0 then {Status=Error; Failures=[||]; Error=Some "unsatisfiable"}
            else {Status=Passed; Failures=[||]; Error=None}
        let rec loop valid invalid =
            let rng = if valid+invalid=0 && settings.TestCases>1L then None else Some(stream.Spawn())
            let outcome = invoke rng None
            observe outcome "generate" None
            if outcome.Failure.IsSome then reduce outcome
            else
                let v,i = if outcome.Verdict="pass" then valid+1,invalid else valid,invalid+1
                if v<10 && i>=50 && not settings.SuppressFilter then
                    { Status=Error; Failures=[||]; Error=Some "filter_too_much" }
                elif int64 v>=settings.TestCases || i>458+100*v || outcome.Case.Nodes.Length=0 then finish v
                else loop v i
        match settings.ReproduceFailure with
        | [||] -> loop 0 0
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
