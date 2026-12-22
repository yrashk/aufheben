namespace Hegel.FSharp

open System.Collections.Generic

module internal Scalar =
    let search attempt =
        let mutable k = 1I
        while attempt k do k <- if k < 5I then k+1I else k*2I
        if k > 5I then
            let mutable a,b = k/2I,k
            while b-a > 1I do
                let mid = (a+b)/2I
                if attempt mid then a <- mid else b <- mid

    let factors value = seq {
        let mutable n = value
        let mutable d = 2I
        while d <= 1000I && d*d <= n do
            if n%d = 0I then
                yield d
                while n%d = 0I do n <- n/d
            d <- d+1I
        if n > 1I then yield n
    }

    let minimize (current:unit -> bigint) attempt prefix =
        attempt 0I |> ignore
        attempt 1I |> ignore
        let start = current()
        let size = int(start.GetBitLength())
        search (fun k -> k < bigint size && attempt (start % (1I <<< (size-int k))))
        let value = current()
        if value > 255I then
            attempt (value >>> (int(value.GetBitLength())-8)) |> ignore
            attempt (value &&& 255I) |> ignore
        let mutable previous = -1I
        while current() > 0I && current() <> previous do
            previous <- current()
            search (fun k -> attempt (previous >>> int k))
            for d in [3I;5I;7I;10I] do
                if current() >= d then attempt (current()/d) |> ignore
            for d in factors (current()) do
                if d > 7I then attempt (current()/d) |> ignore
            for radix in [10I;2I] do
                let n = current()
                let mutable power = radix
                while power < n && n%power = 0I do
                    if n%(power*radix) <> 0I then attempt power |> ignore
                    power <- power*radix
            for step in [2I;1I] do
                let basis = current()
                search (fun k -> basis >= k*step && attempt (basis-k*step))
        let distance = current()
        let bits = int(distance.GetBitLength())
        let mutable keep,step = 2,1
        while bits > 8 && keep < bits && not (prefix (distance >>> (bits-keep))) do
            if keep >= 8 && keep &&& (keep-1) = 0 then step <- keep/2
            keep <- keep+step

    let rank (x:bigint) = 2I * abs x - (if x>0I then 1I else 0I)
    let unrank (x:bigint) = if x.IsEven then -(x/2I) else (x+1I)/2I

    let reduce lo hi initial evaluate =
        let reflected = hi < 0I
        let origin = min hi (max 0I lo)
        let restore x = if reflected then origin-x else origin+x
        let lo,hi,initial =
            if reflected then 0I,hi-lo,origin-initial
            else lo-origin,hi-origin,initial-origin
        let evaluate x eligible = evaluate (restore x) eligible
        let mutable best = initial
        let seen = HashSet<bigint>([initial])
        let replace probe x =
            if x = best then true
            else
                let better = rank x < rank best
                if x >= lo && x <= hi && (better || probe) && seen.Add x && evaluate x better then
                    best <- x
                    true
                else false
        let lower x = replace false x || (x>0I && replace false -x)
        let neighbor delta probe =
            let j = (if lo=0I then best else rank best) + delta
            if j>=0I then
                let x = if lo=0I then j else unrank j
                if probe then replace true x |> ignore
                elif x>=lo && x<=hi && seen.Add x then evaluate x false |> ignore
        let rec untilStable f =
            let old = best
            f()
            if best <> old then untilStable f
        untilStable (fun () ->
            replace false 0I |> ignore
            untilStable (fun () -> minimize (fun () -> best) lower (replace false))
            untilStable (fun () ->
                let mutable a,b = 0I,(if reflected then 0I else best)
                while b-a>1I do
                    let mid = (a+b)/2I
                    if replace false mid then b <- mid else a <- mid)
            neighbor 1I true
            replace true (if lo=0I then hi else lo) |> ignore
            for d in 1I..5I do
                neighbor d false
                neighbor -d false)
        restore best
