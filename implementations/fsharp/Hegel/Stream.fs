namespace Hegel.FSharp

open System
open System.Numerics

module internal Integer =
    let special =
        [| yield! [-8I..8I]
           for i in 4..13 do
               let p = 1I <<< i
               yield! [p; -p; p-1I; 1I-p]
           for i in [15;31;63] do
               yield! [-(1I <<< i); (1I <<< i)-1I] |] |> Array.sort

    let diffuse =
        [| yield! [510510I;6469693230I;304250263527210I;32589158477190044730I]
           for i in 16..65 do yield 1I <<< i
           for i in 5..19 do yield pown 10I i
           let mutable f = 1I
           for i in 1I..20I do
               f <- f*i
               if i >= 9I then yield f |]
        |> Array.collect (fun x -> [|x-1I;x;x+1I;-x-1I;-x;1I-x|])
        |> Array.distinct |> Array.sort

    let outer x =
        let z = Math.Log2 (1. + abs x) / 13.
        0.5 + (if x < 0. then -0.5 else 0.5) * (z / sqrt(2. + z*z))
    let right = outer 256.
    let density = 0.35355339059327423 * (1. + (Math.Log2 257. / 13.) ** 2. / 2.) ** -1.5 / (13. * 257. * log 2.)
    let alpha = 1. / (512. * density + (1. - (right - outer -256.)))
    let beta = alpha * density * 512.
    let edge = alpha * outer -256.
    let cdf x =
        if x < -256. then alpha * outer x
        elif x <= 256. then edge + beta * ((x + 256.) / 512.)
        else edge + beta + alpha * (outer x - right)

    // Match the positive-tail rounding used by the oracle. See LICENSE.expm1.
    let expm1 v =
        let k = int (Math.Round(v * 1.4426950408889634))
        let hi,lo = v - float k * 0.6931471803691238, float k * 1.9082149292705877e-10
        let x = hi - lo
        let c,h = hi - x - lo, 0.5*x*x
        let poly = 1. + h * (-0.03333333333333313 + h * (0.0015873015872548146 +
                    h * (-7.936507578674879e-5 + h * (4.008217827329362e-6 + h * (-2.0109921818362437e-7)))))
        let t = 3. - poly * 0.5 * x
        let e = x * (h * ((poly-t)/(6. - x*t)) - c) - c - h
        let scale = Math.ScaleB(1., k)
        if k > 56 then (x-e+1.) * scale - 1.
        elif k < 20 then (x-e+(1. - 1./scale)) * scale
        else (x-(e+1./scale)+1.) * scale

    let inverse u =
        let value =
            if u > edge && u < edge + beta then -256. + 512. * ((u-edge)/beta)
            else
                let p = if u <= edge then u/alpha else right + (u-edge-beta)/alpha
                let y = 13. * ((2.*p-1.) / sqrt(2.*p*(1.-p)))
                Math.CopySign(expm1 (abs y * log 2.), y)
        bigint (Math.Round(value, MidpointRounding.AwayFromZero))

// SplitMix64, xoshiro256++ and sampler order follow libhegel 0.53.8.
type internal Stream(a:uint64,b:uint64,c:uint64,d:uint64) =
    let mutable a,b,c,d = a,b,c,d
    let mutable weights : float[] = [||]
    let mutable floatWeights : float[] = [||]
    member _.FloatWeights = floatWeights
    static member Seed(seed:uint64) =
        let mutable s = seed
        let mix () =
            s <- s + 0x9e3779b97f4a7c15UL
            let x = (s ^^^ (s >>> 30)) * 0xbf58476d1ce4e5b9UL
            let y = (x ^^^ (x >>> 27)) * 0x94d049bb133111ebUL
            y ^^^ (y >>> 31)
        Stream(mix(),mix(),mix(),mix())

    member _.Word() =
        let value = a + BitOperations.RotateLeft(a+d,23)
        let t = b <<< 17
        c <- c ^^^ a
        d <- d ^^^ b
        b <- b ^^^ c
        a <- a ^^^ d
        c <- c ^^^ t
        d <- BitOperations.RotateLeft(d,45)
        value

    member r.Unit() = float (r.Word() >>> 11) / 9007199254740992.
    member r.Between(lo:uint64,hi:uint64) =
        let count = hi-lo+1UL
        if count=0UL then r.Word()
        else
            let product () = bigint (r.Word()) * bigint count
            let p = product()
            let low = uint64 (p &&& bigint UInt64.MaxValue)
            let carry = if low > 0UL-count then product() >>> 64 else 0I
            lo + uint64 ((p+carry) >>> 64)

    member r.Index(n:int) =
        let product () = (r.Word() >>> 32) * uint64 n
        let x = product()
        let extra = if uint64 (uint32 x) > (1UL <<< 32) - uint64 n then product() >>> 32 else 0UL
        int ((x + extra) >>> 32)

    member private r.Gamma(shape:float) =
        if shape < 1. then r.Gamma(shape+1.) * r.Unit() ** (1./shape)
        else
            let delta = shape - 1./3.
            let scale = 1. / sqrt(9.*delta)
            let rec sample () =
                let x = sqrt(-2. * log(1.-r.Unit())) * cos(2.*Math.PI*r.Unit())
                let t = 1. + scale*x
                if t <= 0. then sample()
                else
                    let v,u = t*t*t,r.Unit()
                    if u < 1. - 0.0331*x*x*x*x || log u < 0.5*x*x + delta*(1.-v+log v)
                    then delta*v else sample()
            sample()

    member private r.Init() =
        let raw = Array.map r.Gamma [|0.08;0.8;0.12;2.2|]
        let total = Array.sum raw
        weights <- Array.map (fun x -> x/total) raw
        // Float distribution parameters precede the first choice, even for integers.
        let fs = Array.init 17 (fun i ->
            let shape = if i=16 then 4. elif i>=9 && i<14 then 0.125 else 0.25
            r.Gamma shape)
        let sum = Array.sum fs
        floatWeights <- Array.map (fun x -> x/sum) fs

    member private _.Inherit(integer,real) =
        weights <- integer
        floatWeights <- real

    member r.Child() =
        let child = Stream(r.Word(),r.Word(),r.Word(),r.Word())
        child.Inherit(weights,floatWeights)
        child

    member r.Spawn() =
        let child = Stream(r.Word(),r.Word(),r.Word(),r.Word())
        child.Init()
        child

    member private r.LargeInteger(lo:bigint,hi:bigint) =
        let center = BigInteger.Clamp(0I,lo,hi)
        let below,above = center-lo,hi-center
        let span = max below above
        let left = Integer.cdf -0.5
        let right = Integer.cdf (min Double.MaxValue (float span) + 0.5)
        let sample = Integer.inverse (left+r.Unit()*(right-left))
        let width = int (min (span.GetBitLength()) (sample.GetBitLength()))
        let magnitude =
            if width=0 then 0I
            else
                let floor = 1I <<< (width-1)
                let room = min (floor-1I) (span-floor)
                let bits = int (room.GetBitLength())
                let mask = (1I <<< bits)-1I
                let rec offset () =
                    // Each sampled byte consumes a fresh next_u32.
                    let mutable n = 0I
                    for i in 0..8..bits-1 do
                        n <- n ||| (bigint ((r.Word() >>> 32) &&& 255UL) <<< i)
                    n <- n &&& mask
                    if n>room then offset() else n
                floor + offset()
        if magnitude<=below && (magnitude>above || r.Word() >>> 63 <> 0UL)
        then center-magnitude else center+magnitude

    member r.Integer(lo:bigint,hi:bigint) =
        if lo = hi then lo
        else
            let u = r.Unit()
            let pool = Array.filter (fun v -> lo <= v && v <= hi)
            let pick (xs:bigint[]) = xs[r.Index(xs.Length)]
            let interval () =
                let left,right = Integer.cdf (float lo - 0.5),Integer.cdf (float hi + 0.5)
                if right-left >= 1e-13 then
                    BigInteger.Clamp(Integer.inverse (left+r.Unit()*(right-left)),lo,hi)
                else
                    let n,size = hi-lo+1I,1I <<< 128
                    let product () = (bigint (r.Word()) ||| (bigint (r.Word()) <<< 64)) * n
                    let p = product()
                    let carry = if p % size > size-n then product() >>> 128 else 0I
                    lo + ((p+carry) >>> 128)
            let wide = lo < -(1I <<< 127) || hi >= (1I <<< 127)
            if not wide && hi-lo < 256I then
                if u >= 0.5 then interval()
                else
                    let xs = Array.concat [Integer.special;Integer.diffuse;[|lo;hi|]] |> pool |> Array.distinct |> Array.sort
                    if u < float xs.Length * 0.01 then pick xs else interval()
            elif u < weights[0] then pick (Array.distinct [|lo;hi;lo+1I;hi-1I|])
            elif u < weights[0]+weights[1] && (pool Integer.special).Length > 0 then pick (pool Integer.special)
            else
                let fallback () = if wide then r.LargeInteger(lo,hi) else interval()
                if u >= weights[0]+weights[1]+weights[2] then fallback()
                else
                    let candidates =
                        if wide then
                            [| for i in 1..min 128 (int ((hi-lo).GetBitLength())) do
                                   yield -(1I <<< i)
                                   yield 1I <<< i |] |> Array.sort
                        else Integer.diffuse
                    match pool candidates with
                    | [||] -> fallback()
                    | xs -> pick xs
