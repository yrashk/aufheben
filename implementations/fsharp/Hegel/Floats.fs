namespace Hegel.FSharp

open System
open System.Numerics

// Binary64 tape and distribution categories follow libhegel 0.53.8.
module internal Floats =
    type Options =
        { Narrow:bool; Low:float option; High:float option; OpenLow:bool; OpenHigh:bool
          Nan:bool option; Infinity:bool option; Subnormal:bool option }

    let defaults narrow =
        { Narrow=narrow; Low=None; High=None; OpenLow=false; OpenHigh=false
          Nan=None; Infinity=None; Subnormal=None }

    let private mask = (1UL <<< 52)-1UL
    let private bits = BitConverter.DoubleToUInt64Bits
    let private real = BitConverter.UInt64BitsToDouble
    let private flip (r:Stream) = r.Word() >>> 63 <> 0UL
    let private pow2 e = Math.ScaleB(1.,e)

    let create opts =
        let narrow = opts.Narrow
        let e,m = if narrow then 127,23 else 1023,52
        let normal,tiny = pow2 (1-e),pow2 (1-e-m)
        let largest = if narrow then float Single.MaxValue else Double.MaxValue
        let next x = if narrow then float (MathF.BitIncrement(float32 x)) else Math.BitIncrement x
        let toBits x = if narrow then uint64 (BitConverter.SingleToUInt32Bits(float32 x)) else bits x
        let ofBits b = if narrow then float (BitConverter.UInt32BitsToSingle(uint32 b)) else real b
        let both = opts.Low.IsSome && opts.High.IsSome
        let any = opts.Low.IsSome || opts.High.IsSome
        let allowNan = defaultArg opts.Nan (not any)
        let allowInfinity = defaultArg opts.Infinity (not both)
        let lower,upper = defaultArg opts.Low -infinity,defaultArg opts.High infinity
        if (any && allowNan) || (both && allowInfinity) ||
           ofBits (toBits lower)<>lower || ofBits (toBits upper)<>upper then
            invalidArg "bounds" "Incompatible float bounds"
        let admits = lower<normal && upper > -normal
        if not admits && opts.Subnormal=Some true then invalidArg "bounds" "Subnormals excluded"
        let snm = if defaultArg opts.Subnormal admits then tiny else normal
        let neighbor x = if not narrow && x=0. && Double.IsNegative(x) then 0. else next x
        let lo = if opts.OpenLow then next lower else lower
        let hi = if opts.OpenHigh then -(next -upper) else upper
        let simplestPositive a b =
            if ceil a <= b then ceil a
            else
                let l = bits a
                let rec clear h =
                    if h &&& mask = 0UL || (h &&& (h-1UL)) < l then real h
                    else clear (h &&& (h-1UL))
                clear (bits b)
        let simplest =
            if lo>0. then simplestPositive (max lo snm) hi
            elif hi<0. then -simplestPositive (max -hi snm) -lo
            elif hi=0. then hi
            else 0.
        let valid x =
            if Double.IsNaN x then allowNan
            elif (not allowInfinity && Double.IsInfinity x) || x<lo || x>hi then false
            elif x=0. then (if Double.IsNegative(x) then bits lo<>0UL else not (Double.IsNegative(hi)))
            else abs x>=snm
        if not (valid simplest) || (lo=0. && hi=0. && bits lo<bits hi) ||
           (opts.OpenLow && lower=infinity) || (opts.OpenHigh && upper= -infinity) then
            invalidArg "bounds" "Empty float interval"
        let constraints = FloatBounds(lo,hi,allowNan,allowInfinity,snm)
        let project x =
            if not narrow || not (Double.IsFinite x) then x
            elif Single.IsFinite(float32 x) then float (float32 x)
            else
                let a,b = max lo -largest,min hi largest
                float (float32 (a+(b-a)*(float (bits x &&& mask)/float mask)))
        let pick (r:Stream) xs =
            let pool = xs |> Array.filter valid |> Array.distinctBy bits
            if pool.Length=0 then None else Some pool[r.Index pool.Length]
        let signed r draw =
            let neg = flip r
            let trySign negative =
                let a = max snm (if negative then -hi else lo)
                let b = min Double.MaxValue (if negative then -lo else hi)
                if a>b then None
                else draw a b |> Option.map (fun x -> if negative then -x else x)
            trySign neg |> Option.orElseWith (fun () -> trySign (not neg))
        let band r first last =
            signed r (fun a b ->
                let l,h = bits (max a first),bits (min b last)
                if l>h then None
                else
                    let start = r.Between(l >>> 52,h >>> 52) <<< 52
                    Some (real (r.Between(max l start,min h (start+mask)))))
        let integral r half =
            signed r (fun a b ->
                let shift = if half then 0.5 else 0.
                let low = max (if half then 0. else 1.) (ceil (a-shift))
                let high = min (if half then pow2 m-1. else pow2 (m+1)) (floor (b-shift))
                if low>high then None
                else
                    let l,h = uint64 low,uint64 high
                    let width = 64-BitOperations.LeadingZeroCount l
                    let start = 1UL <<< (width+r.Index(65-BitOperations.LeadingZeroCount(h)-width))
                    Some (float (r.Between(max l (start >>> 1),min h (start-1UL)))+shift))
        let edge r nearOne =
            signed r (fun a b ->
                let l,h = toBits a,toBits (min b largest)
                if nearOne then
                    let one,span = toBits 1.,1UL <<< (m-1-r.Index m)
                    let side below =
                        let x = max l (if below then one-2UL*span+1UL else one)
                        let y = min h (if below then one-1UL else one+span-1UL)
                        if x<=y then Some (ofBits (r.Between(x,y))) else None
                    let first = flip r
                    side first |> Option.orElseWith (fun () -> side (not first))
                else
                    let first,last = max 1UL ((l+(1UL <<< m)-1UL) >>> m),h >>> m
                    if first>last then None
                    else
                        let v = r.Between(first,last) <<< m
                        Some (ofBits (if flip r && v>l then v-1UL else v)))
        let fraction r =
            let dec = flip r
            let q = if dec then pown 10UL (1+r.Index 8) else 2UL*r.Between(1UL,500UL)+1UL
            let n = r.Between(1UL,if dec then 100UL*q else 300UL)
            let n = if n%(if dec then 5UL else q)=0UL then n+1UL else n
            let x = (if flip r then -float n else float n)/float q
            if valid x then Some x
            elif valid -x then Some -x
            elif not (Double.IsFinite(hi-lo)) then None
            else
                let d = 2UL*r.Between(1UL,500UL)+1UL
                Some (lo+(hi-lo)*(float (r.Between(1UL,d-1UL))/float d))
        let category r i =
            match i with
            | 0 -> pick r [|lo;hi;neighbor lo;lo+1.;hi-1.;-(neighbor -hi)|]
            | 1 -> band r normal (Math.BitDecrement 0.1)
            | 2 -> band r tiny (normal-tiny)
            | 3 -> edge r true
            | 4 | 5 -> integral r (i=5)
            | 6 -> band r (pow2 e) largest
            | 7 | 8 ->
                let k = if i=7 then (1+e)/2 else (1-e)/2
                band r (pow2 (k-(if i=7 then 1 else 2))) (Math.BitDecrement(pow2 (k+1)))
            | 9 when allowNan ->
                let sign = if flip r then 1UL <<< 63 else 0UL
                let payload = if flip r then 1UL <<< 51 else r.Between(1UL,mask)
                Some (real (sign ||| 0x7ff0000000000000UL ||| payload))
            | 10 -> pick r [|infinity;-infinity|]
            | 11 -> pick r [|largest;-largest|]
            | 12 -> pick r [|pow2 (m+1);-(pow2 (m+1))|]
            | 13 -> pick r [|0.;-0.|]
            | 14 -> edge r false
            | 15 -> fraction r
            | _ -> None
        let sample (r:Stream) =
            let u = r.Unit()
            let mutable total,i = 0.,0
            while i<r.FloatWeights.Length && u>=total do
                total <- total+r.FloatWeights[i]
                i <- i+1
            let choice = if u<total then category r (i-1) else None
            match choice with
            | Some v when valid v -> v
            | _ ->
                match (if flip r then band r snm Double.MaxValue else None) with
                | Some v -> v
                | None ->
                    let t = r.Unit()
                    let x = max lo -Double.MaxValue * (1.-t) + min hi Double.MaxValue * t
                    if valid x then x else simplest
        let draw rng = FloatBits (bits (rng |> Option.map sample |> Option.defaultValue simplest))
        let allowed = function FloatBits b -> valid (real b) | _ -> false
        fun (tc:TestCase) ->
            match tc.Sized(constraints,allowed,draw) with
            | FloatBits b -> project (real b)
            | _ -> invalidOp "Float"

type FloatingGenerator<'T> internal (opts:Floats.Options,convert:'T -> float,project:float -> 'T) =
    inherit Generator<'T>("float",Floats.create opts >> project)
    member _.Min x = FloatingGenerator({opts with Low=Some (convert x);OpenLow=false},convert,project)
    member _.Max x = FloatingGenerator({opts with High=Some (convert x);OpenHigh=false},convert,project)
    member _.MinExclusive x = FloatingGenerator({opts with Low=Some (convert x);OpenLow=true},convert,project)
    member _.MaxExclusive x = FloatingGenerator({opts with High=Some (convert x);OpenHigh=true},convert,project)
    member _.AllowNan b = FloatingGenerator({opts with Nan=Some b},convert,project)
    member _.AllowInfinity b = FloatingGenerator({opts with Infinity=Some b},convert,project)
    member _.AllowSubnormal b = FloatingGenerator({opts with Subnormal=Some b},convert,project)

type DoubleGenerator = FloatingGenerator<float>
type FloatGenerator = FloatingGenerator<float32>
