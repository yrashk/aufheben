namespace Hegel.FSharp

open System.Collections.Generic
open Lists

module internal ChildShrink =
    let private coord i (x,y) = if i=0 then x else y
    let private update i v (x,y) = if i=0 then v,y else x,v

    // Cache whole tapes in creation order, even if the callback visits
    // the right-hand child first. A partial replay always runs the callback.
    let siblings (lo,hi) (low,high) x y evaluate =
        let mutable best = x,y
        let cache = Dictionary<bigint*bigint,bool>()
        cache[best] <- true
        let child n = Clone [|Number n|]
        let empty = Clone [||]
        let tape (a,b) = [|child a; child b|]
        let cut xs = evaluate xs false true |> ignore
        let structural first =
            let a,b = best
            let donor =
                if first && (b<lo || b>hi) then
                    let center = min hi (max lo 0I)
                    if b=min high (max low 0I) || lo=hi then center
                    elif center<hi then center+1I else center-1I
                else b
            if not (cache.Keys |> Seq.exists (fun (v,_) -> v=donor)) then
                for _ in 1..2 do cut [|child b|]
            if a=b then cut [|empty; empty|]
            cut [|empty; empty|]
            cut [|empty; child b|]
            cut [|child a; empty|]
        let descend () =
            for i in 0..1 do
                let attempt v eligible =
                    let key = update i v best
                    if not (cache.ContainsKey key) then cache[key] <- evaluate (tape key) eligible false
                    cache[key]
                let delete _ =
                    let xs = tape best
                    xs[i] <- empty
                    cut xs
                let l,h = if i=0 then lo,hi else low,high
                let v = Scalar.reduceFrom 1 l h (coord i best) attempt 1 delete
                best <- update i v best
        structural true
        let rec settle () =
            let before = best
            descend()
            if best<>before then settle()
        settle()
        if best<>(x,y) then
            descend()
            structural false
        tape best

    // Both choices shrink toward the same origin. Reflect all-negative
    // ranges so the passes operate on distances from the nearest endpoint.
    let pair depth wrap lo hi high x y evaluate =
        let reflected = hi < 0I
        let origin = min hi (max 0I lo)
        let restore v = if reflected then origin-v else origin+v
        let lo,hi,second,a,b =
            if reflected then 0I,hi-lo,hi-lo,origin-x,origin-y
            else lo-origin,hi-origin,high-origin,x-origin,y-origin
        let tape (a,b) = wrap depth [|Number (restore a); Number (restore b)|]
        let mutable best = a,b
        let mutable checkpoint = best
        let changed = HashSet<int>()
        let seen = Dictionary<bigint*bigint,bool>()
        seen[best] <- true
        let mutable improvements = 0
        let key (a,b) = Scalar.rank a,Scalar.rank b
        let attempt mode a b =
            let lower = key (a,b) < key best
            if improvements>=500 || a<lo || a>hi || b<lo || b>second || (mode=Reduce && not lower) then false
            else
                let candidate = a,b
                if mode=Continuation || not (seen.ContainsKey candidate) then
                    seen[candidate] <- evaluate (tape candidate) lower false
                if lower && seen[candidate] then
                    best <- candidate
                    improvements <- improvements+1
                    for i in 0..1 do
                        if coord i best <> coord i checkpoint then changed.Add i |> ignore
                    true
                else false
        let lower = attempt Reduce
        let current i = coord i best
        let replace mode i v =
            let a,b = update i v best
            v=current i || attempt mode a b
        let rec stable pass =
            let before = best
            pass()
            if best<>before then stable pass
        let direction (v:bigint) = if v<0I then -1I else 1I
        let paired = min (-lo) hi
        let index v = if abs v<=paired then Scalar.rank v else abs v+paired
        let at j =
            if j<=2I*paired then Scalar.unrank j
            elif lo=0I || hi > -lo then j-paired else paired-j
        let limit i = (if i=0 then hi else second)-lo
        let offset () =
            let a,b = best
            if changed.Count=2 && a<>0I && b<>0I then
                for sign in [1I; if lo<0I then -1I] do
                    Scalar.search (fun k ->
                        k<=min (abs a) (abs b) &&
                        lower (sign*(a-direction a*k)) (sign*(b-direction b*k)))
                changed.Clear()
                checkpoint <- best
        let duplicates () =
            if fst best=snd best && fst best<>0I then
                lower 0I 0I |> ignore
                let a = fst best
                let dir = direction a
                let both v = lower v v
                Scalar.search (fun k -> both (dir*(abs a >>> int k)))
                for step in [2I;1I] do
                    if fst best<>0I then Scalar.search (fun k -> both (fst best-dir*k*step))
        let trivial () =
            for i in 0..1 do replace Reduce i 0I |> ignore
        let reorder () =
            let a,b = best
            if Scalar.rank b < Scalar.rank a then
                if a<=second then lower b a |> ignore
                else
                    let move () = attempt Continuation b (min 1I second)
                    if not (move()) then move() |> ignore
        let deletions () =
            let a,b = best
            let cut xs = evaluate (wrap depth xs) false true |> ignore
            let single v = cut [|Number (restore (if v>hi then min 1I hi else v))|]
            cut [||]
            single b
            single a
            for _ in 1..7 do cut [||]
            single b
        let zero () =
            lower 0I 0I |> ignore
            stable trivial
        let signs () =
            for i in 0..1 do
                replace Reduce i 0I |> ignore
                if current i<0I then replace Reduce i (-current i) |> ignore
        let magnitude () =
            for i in 0..1 do
                let tryValue v =
                    let ok = replace Reduce i v || (v>0I && replace Reduce i (-v))
                    if ok then offset()
                    ok
                Scalar.minimize (fun () -> abs (current i)) tryValue
                    (fun v -> replace Reduce i (direction (current i)*v))
        let bisect () =
            if not reflected then
                for i in 0..1 do
                    let mutable l,h = 0I,current i
                    while h-l>1I do
                        let m = (l+h)/2I
                        if replace Reduce i m then h <- m else l <- m
        let transfer () =
            let a,b = best
            if a<>0I && not (lower 0I (a+b)) then
                let mutable l,h = 0I,abs a
                while h-l>1I do
                    let m = (l+h)/2I
                    let v = direction a*m
                    if lower v (a+b-v) then h <- m else l <- m
        let together () =
            let a,b = best
            Scalar.search (fun k -> k<=abs a && lower (a-direction a*k) (b-direction a*k))
        let bump () =
            let a,b = best
            let j = index a
            if j>0I then
                if a<0I then lower (-a) (-b) |> ignore
                for v in List.distinct [0I; at (j-1I)] do
                    lower v b |> ignore
                    lower v 0I |> ignore
                    let shift k = index b+k<=limit 1 && lower v (at (index b+k))
                    if not (List.exists shift [1I;2I;4I]) then
                        let mutable k = 1I
                        while k<=128I && k<=limit 1 do
                            lower v (at (k-1I)) |> ignore
                            lower v (at k) |> ignore
                            k <- k*2I
                        lower v (at (limit 1)) |> ignore
        let neighbor i anchor delta =
            let j = index anchor+delta
            if j>=0I && j<=limit i then replace Probe i (at j) |> ignore
        let shorten () =
            for i in 0..1 do
                neighbor i (current i) 1I
                replace Probe i (at (limit i)) |> ignore
        let mutate () =
            let anchors = best
            for i in 0..1 do
                for d in 1I..5I do
                    neighbor i (coord i anchors) d
                    neighbor i (coord i anchors) (-d)
        let rec schedule passes =
            let productive pass =
                let before = best
                pass()
                best<>before
            let improved,idle = List.partition productive passes
            if not (List.isEmpty improved) then schedule (improved @ idle)
        let rec descend level =
            if level=depth then
                schedule [ (fun () -> stable duplicates); (fun () -> stable trivial); reorder; deletions
                           zero; signs; (fun () -> stable magnitude); (fun () -> stable bisect)
                           offset; (fun () -> stable transfer); together; bump; shorten; mutate ]
            else
                let delete () =
                    if level>0 then
                        for _ in 1..9 do evaluate (wrap level [||]) false true |> ignore
                    evaluate (wrap (level+1) [||]) false true |> ignore
                delete()
                let before = best
                stable (fun () -> descend (level+1))
                if best<>before then
                    descend (level+1)
                    delete()
        descend 0
        tape best
