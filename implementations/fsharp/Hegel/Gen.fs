namespace Hegel.FSharp

open System

// API and computation expression adapted from hegeldev/hegel d5c3c738 (LICENSE.hegel).
[<RequireQualifiedAccess>]
module Gen =
    let recursive (baseCase:Generator<'T>) (extend:Generator<'T> -> Generator<'T>) =
        RecursiveGenerator(baseCase,extend,32,100)
    let float32 = FloatingGenerator<float32>(Floats.defaults true,float,float32)
    let float = FloatingGenerator<float>(Floats.defaults false,id,id)
    let guid = UuidGenerator(None)
    let ipAddress = IpAddressGenerator(None)
    let constant value = Generator("constant",fun _ -> value)
    let map f (g:Generator<_>) = Generator("map",fun tc -> f (g.Generate tc))
    let bind (f:_ -> Generator<_>) (g:Generator<_>) = Generator("flatmap",fun tc -> (f (g.Generate tc)).Generate tc)
    let item values =
        let xs = Seq.toArray values
        if xs.Length=0 then invalidArg "values" "Empty sample"
        Generator("sample",fun tc -> xs[int (tc.Integer(0I,bigint (xs.Length-1)))])
    let oneOf (generators:seq<Generator<'T>>) =
        let gs = Array.ofSeq generators
        if gs.Length=0 then invalidArg "generators" "Empty alternatives"
        let label = "branch:" + (gs |> Seq.map _.Label |> String.concat ",")
        Generator(label,fun tc -> gs[int (tc.Integer(0I,bigint (gs.Length-1)))].Generate tc)
    let filter predicate (g:Generator<_>) =
        Generator("filter",fun tc ->
            let rec attempt remaining =
                if remaining=0 then raise Interrupted
                let x = tc.Span("attempt",fun () -> g.Generate tc)
                if predicate x then x else attempt (remaining-1)
            attempt 3)
    let tuple2 (a:Generator<_>) (b:Generator<_>) =
        Generator("tuple:"+a.Label+","+b.Label,fun tc -> a.Generate tc,b.Generate tc)
    let tuple3 (a:Generator<_>) (b:Generator<_>) (c:Generator<_>) =
        Generator("tuple:"+a.Label+","+b.Label+","+c.Label,fun tc -> a.Generate tc,b.Generate tc,c.Generate tc)
    /// Draw a count, then that many integers. Shrinking assumes a count-only predicate.
    let counted (maximum:int) (sized:bool) =
        if maximum<0 then invalidArg "maximum" "Expected a nonnegative count maximum"
        let integers (hi:int) = IntegerGenerator<int>(bigint,int,0I,bigint hi)
        Generator("counted",fun tc ->
            if tc.Nodes.Length<>0 then invalidOp "Expected an initial counted draw"
            if maximum>65 && tc.ReplayRemaining.IsNone then raise (InvalidCountMaximum())
            tc.Counted <- Some(maximum,sized)
            let n = (integers maximum).Generate tc
            // Validate the recorded length before Array.init allocates storage.
            if tc.ReplayRemaining |> Option.exists (fun remaining -> n>remaining) then
                raise (DidNotReproduceException "Missing counted elements")
            let element = integers (Counted.bound maximum sized n)
            Array.init n (fun _ -> element.Generate tc))
    let list (g:Generator<'T>) : ListGen<'T> = CollectionGen(g,0,None,None,List.ofArray)
    let array (g:Generator<'T>) : ArrayGen<'T> = CollectionGen(g,0,None,None,id)
    let set (g:Generator<'T>) : SetGen<'T> = CollectionGen(g,0,None,Some box,Set.ofArray)
    let mapOf keys values = CollectionGen(tuple2 keys values,0,None,Some (fst >> box),Map.ofArray)
    let weightedBool p =
        if not (p>=0. && p<=1.) then invalidArg "p" "Probability outside [0,1]"
        let forced = if p=0. || p=1. then Some (p=1.) else None
        Generator("boolean",fun tc -> tc.Span("bool",fun () -> tc.Boolean(p,forced,false)))
    let string = TextGenerator(Strings.defaults)
    let bytes = BinaryGenerator(0,None)
    let char =
        IntegerGenerator<int>(bigint,int,0I,65535I)
        |> filter (fun n -> not (Char.IsSurrogate(char n)))
        |> map char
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
