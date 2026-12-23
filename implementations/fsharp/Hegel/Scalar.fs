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

    let reduceFrom level lo hi initial evaluate depth cut =
        let reflected = hi < 0I
        let origin = min hi (max 0I lo)
        let restore x = if reflected then origin-x else origin+x
        let lo,hi,initial =
            if reflected then 0I,hi-lo,origin-initial
            else lo-origin,hi-origin,initial-origin
        let evaluate x eligible = evaluate (restore x) eligible
        let mutable best = initial
        let seen = Dictionary<bigint,bool>()
        seen[initial] <- true
        let fails x eligible =
            if not (seen.ContainsKey x) then seen[x] <- evaluate x eligible
            seen[x]
        let replace probe x =
            if x = best then true
            else
                let better = rank x < rank best
                if x >= lo && x <= hi && (better || probe) && fails x better && better then
                    best <- x
                    true
                else false
        let lower x = replace false x || (x>0I && replace false -x)
        let neighbor delta anchor =
            let paired = min (-lo) hi
            let j = (if abs anchor <= paired then rank anchor else abs anchor + paired) + delta
            if j>=0I && j<=hi-lo then
                let x = if j<=2I*paired then unrank j elif hi > -lo then j-paired else paired-j
                replace true x |> ignore
        let rec untilStable f =
            let old = best
            f()
            if best <> old then untilStable f
        let bisect () =
            let mutable a,b = 0I,(if reflected then 0I else best)
            while b-a>1I do
                let mid = (a+b)/2I
                if replace false mid then b <- mid else a <- mid
        let mutate () =
            let anchor = best
            for d in 1I..5I do
                neighbor d anchor
                neighbor -d anchor
        let magnitude () =
            minimize (fun () -> abs best) lower (fun x -> replace false (if best < 0I then -x else x))
        let shorten () =
            neighbor 1I best
            replace true (if hi > -lo then hi else lo) |> ignore
        let rec schedule passes =
            let productive step =
                let before = best
                step()
                best <> before
            let improved,idle = List.partition productive passes
            if not (List.isEmpty improved) then schedule (improved @ idle)
        // Bind deletion and individual minimization bisect independently.
        let delete level =
            if level>0 then for _ in 1..9 do cut level
        let passes = [
            (fun () -> replace false 0I |> ignore)
            if depth>0 then (fun () -> delete depth)
            (fun () -> if best < 0I then replace false (-best) |> ignore)
            (fun () -> untilStable magnitude)
            (fun () -> untilStable bisect)
            (fun () ->
                untilStable bisect
                fails (best - bigint best.Sign) false |> ignore)
            shorten
            mutate
        ]
        let rec descend level =
            if level=depth then schedule passes
            else
                delete level
                cut (level+1)
                let before = best
                untilStable (fun () -> descend (level+1))
                if best<>before then
                    descend (level+1)
                    delete level
                    cut (level+1)
        descend level
        restore best

    let reduce = reduceFrom 0
