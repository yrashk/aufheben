namespace Hegel.FSharp

open System.Collections.Generic

type internal Value = Bit of bool | Number of bigint | Bytes of byte[] | Text of string | FloatBits of uint64 | Clone of Value[]

// List passes operate on values. Chunk deletion instead works on the
// interleaved continuation flags and integer choices, including partial tapes.
module internal Lists =
    type Mode = Reduce | Probe | Inspect | Continuation

    let variableTape (xs:bigint[]) =
        Array.init (2*xs.Length+1) (fun i ->
            if i%2=0 then Bit (i<2*xs.Length) else Number xs[i/2])

    let numeric = function Bit true -> 1I | Bit false -> 0I | Number x -> x | _ -> invalidOp "Non-numeric choice"
    let cut i n (xs:'a[]) = Array.append xs[..i-1] xs[i+n..]

    let reduce (initial:bigint[]) minimum limit high (stream:Stream) evaluate =
        let pair = minimum=limit
        let tape xs = if pair then Array.map Number xs else variableTape xs
        let mutable improvements = 0
        let mutable best,checkpoint = initial,initial
        let changed = HashSet<int>()
        let seen = Dictionary<bigint[],bool>(HashIdentity.Structural)
        seen[initial] <- true
        let attempt mode (xs:bigint[]) =
            let better = xs.Length<best.Length || (xs.Length=best.Length && xs<best)
            if improvements >= 500 || xs.Length<minimum || (not better && mode=Reduce) then false
            else
                let eligible = better && mode<>Inspect
                if mode=Continuation || not (seen.ContainsKey xs) then
                    if mode=Probe then stream.Spawn() |> ignore
                    seen[xs] <- evaluate (tape xs) eligible false
                if eligible && seen[xs] then
                    improvements <- improvements + 1
                    best <- xs
                    if xs.Length<>checkpoint.Length then changed.Clear()
                    else
                        for i in 0..xs.Length-1 do
                            if xs[i]<>checkpoint[i] then changed.Add i |> ignore
                    true
                else false
        let replace mode i x =
            if best[i]=x then true
            elif x<0I || x>high then false
            else
                let xs = Array.copy best
                xs[i] <- x
                attempt mode xs
        let offset () =
            let active = changed |> Seq.filter (fun i -> best[i]>0I) |> Set.ofSeq
            if active.Count>=2 then
                let basis = best
                let bound = active |> Seq.map (fun i -> basis[i]) |> Seq.min
                Scalar.search (fun k ->
                    k<=bound && attempt Reduce (basis |> Array.mapi (fun i x -> if active.Contains i then x-k else x)))
                changed.Clear()
                checkpoint <- best
        let rec repeat f =
            let old = best
            f()
            if not (obj.ReferenceEquals(old,best)) then repeat f
        let binary () =
            repeat (fun () ->
                for i in 0..best.Length-1 do
                    let lower x =
                        if replace Reduce i x then
                            offset()
                            true
                        else false
                    Scalar.minimize (fun () -> best[i]) lower (replace Reduce i))
        let group (places:int[]) =
            let lower x =
                x>=0I && attempt Reduce (best |> Array.mapi (fun i v -> if Array.contains i places then x else v))
            lower 0I |> ignore
            let basis = best[places[0]]
            Scalar.search (fun k -> lower (basis >>> int k))
            for step in [2I;1I] do Scalar.search (fun k -> lower (best[places[0]]-step*k))
        let duplicates () =
            if best.Length>=2 then
                attempt Reduce [||] |> ignore
                repeat (fun () ->
                    let snapshot = best
                    let groups = Array.init snapshot.Length id |> Array.groupBy (fun i -> snapshot[i])
                    for value,places in groups do
                        if value<>0I && places.Length>=2 then
                            group places
                            if places.Length>=3 && places.Length<=8 then
                                for skip in places do
                                    if places |> Array.forall (fun i -> best[i]=value) then
                                        group (Array.filter ((<>) skip) places))
        let partials = HashSet<Value[]>(HashIdentity.Structural)
        let raw (choices:Value[]) =
            let xs = ResizeArray<bigint>()
            let mutable i = 0
            while i<choices.Length && (i%2=1 || xs.Count<minimum || numeric choices[i]<>0I) do
                if i%2=1 then xs.Add(numeric choices[i])
                i <- i+1
            if i<choices.Length then attempt Reduce (xs.ToArray()) |> ignore
            else
                let prefix = Array.init i (fun j -> if j%2=0 then Bit true else Number xs[j/2])
                let starts values =
                    let full = tape values
                    full.Length>=i && full[..i-1]=prefix
                let longer (path:Value[]) = path.Length>i && path[..i-1]=prefix
                if not (Seq.exists starts seen.Keys || Seq.exists longer partials) then
                    partials.Add prefix |> ignore
                    evaluate prefix false true |> ignore
        let deleteSpans () =
            repeat (fun () ->
                let mutable k,previous = 0,-1
                while k < 2*best.Length do
                    let shorter = cut (k/2) 1 best
                    if shorter.Length>=minimum then attempt Reduce shorter |> ignore
                    elif previous<>k/2 then
                        previous <- k/2
                        raw (tape shorter)
                    k <- k+1)
        // Repeated typed windows suggest cuts between their starts.
        // Keep distinct cuts even if they interrupt at the same prefix.
        let repeatCuts (original:Value[]) =
            let forced i = i%2=0 && (i/2<minimum || i/2=limit)
            let cuts = HashSet<int*int>()
            for width in 4 .. -1 .. 1 do
                let last = Dictionary<Value[],int>(HashIdentity.Structural)
                for i in 0..original.Length-width do
                    let key = original[i..i+width-1]
                    match last.TryGetValue key with
                    | true,j when i-j>=2 && Seq.forall (fun k -> forced (i+k)=forced (j+k)) {0..width-1} ->
                        cuts.Add((j,i)) |> ignore
                    | _ -> ()
                    last[key] <- i
            for start,finish in Seq.sortDescending cuts do
                let current = tape best
                if finish<=current.Length then raw (cut start (finish-start) current)
        let chunks () =
            let original = tape best
            let n = original.Length
            for k in 5 .. -1 .. 1 do
                for i in 0..n-k do raw (cut i k original)
            for k in min 8 (n-1) .. -1 .. 1 do
                for i in n-k-1 .. -1 .. 0 do
                    let shorter = cut i k original
                    raw shorter
                    if i>0 && numeric original[i-1]<>0I then
                        shorter[i-1] <- match original[i-1] with Bit _ -> Bit false | Number x -> Number (x-1I) | _ -> invalidOp "Non-numeric choice"
                        raw shorter
            repeatCuts original
            let current = tape best
            let mutable k = current.Length
            while k>0 do
                let mutable i = 0
                while i+k<=current.Length do
                    if numeric current[i]=0I then i <- i+1
                    else
                        let zeroed = Array.copy current
                        for j in i..i+k-1 do zeroed[j] <- if j%2=0 then Bit false else Number 0I
                        let forced = (i+k=current.Length && best.Length=limit) ||
                                     Seq.exists (fun j -> i<=2*j && 2*j<i+k) {0..minimum-1}
                        if not forced then raw zeroed
                        i <- i+k
                k <- k/2
        let coordinated () =
            let n = best.Length
            let two i x j y =
                let xs = Array.copy best
                xs[i] <- x
                xs[j] <- y
                attempt Reduce xs
            repeat (fun () ->
                for gap in 1 .. min 7 (n-1) do
                    for i in n-gap-1 .. -1 .. 0 do
                        let j = i+gap
                        let total = best[i]+best[j]
                        if not (total<=high && two i 0I j total) then
                            let mutable left = 0I
                            let mutable right = best[i]
                            while right-left > 1I do
                                let mid = (left+right)/2I
                                if total-mid <= high && two i mid j (total-mid) then right <- mid
                                else left <- mid)
            for i in 0..n-1 do
                for j in i+1 .. min (n-1) (i+3) do
                    let x,y = best[i],best[j]
                    Scalar.search (fun k -> k<=x && k<=y && two i (x-k) j (y-k))
            if n<limit then attempt Reduce best[..n-2] |> ignore
            // Odd gaps reach continuation flags on the interleaved tape.
            for gap in (if pair then [2] else [1..3]) do
                for i in 0..n-1 do
                    if best.Length=n && gap=1 then attempt Reduce best[..i-1] |> ignore
                    if best.Length=n && best[i]>0I then
                        for v in List.distinct [0I;best[i]-1I] do
                            if best.Length=n && gap=2 && i+1<n then
                                let b = best[i+1]
                                if pair then two i v (i+1) b |> ignore
                                let bump k = b+k<=high && two i v (i+1) (b+k)
                                if not (List.exists bump [1I;2I;4I]) then
                                    let mutable k = 1I
                                    while k<=128I && k<=high do
                                        two i v (i+1) (k-1I) |> ignore
                                        two i v (i+1) k |> ignore
                                        k <- k*2I
                                    two i v (i+1) high |> ignore
                            elif best.Length=n && gap<>2 then
                                let xs = Array.copy best
                                xs[i] <- v
                                if gap=1 then attempt Reduce xs |> ignore
                                let size = i+(gap+1)/2
                                if size<n then attempt Reduce xs[..size-1] |> ignore
                                elif size=n && n<limit then
                                    let prefix = tape xs
                                    prefix[prefix.Length-1] <- Bit true
                                    for _ in 1..3 do raw prefix
        let redistribute () =
            repeat (fun () ->
                for gap in 1..min 7 (best.Length-1) do
                    for i in best.Length-gap-1 .. -1 .. 0 do
                        let xs = Array.copy best
                        xs[i+gap] <- xs[i+gap]+xs[i]
                        xs[i] <- 0I
                        attempt Reduce xs |> ignore)
            if best.Length>1 && best.Length<limit then attempt Reduce best[..best.Length-2] |> ignore
            let mutable j = 1
            while j<best.Length do
                attempt Reduce best[..j-1] |> ignore
                j <- j+1
            for target in List.distinct [0I; Array.last best - 1I] do
                if target>=0I then
                    let lowered = Array.copy best
                    lowered[lowered.Length-1] <- target
                    attempt Reduce lowered |> ignore
                    if best.Length<limit then
                        let prefix = tape lowered
                        prefix[prefix.Length-1] <- Bit true
                        for _ in 1..3 do raw prefix
        let probe () =
            for i in 0..best.Length-1 do
                replace Probe i (best[i]+1I) |> ignore
                replace Probe i high |> ignore
            if best.Length>0 && best.Length<limit then
                let r = stream.Spawn()
                let xs = ResizeArray<bigint>(best)
                let p = 1. - 1./(2. + min 5. (float (limit-minimum)/2.))
                let cutoff = uint64 (System.Math.Clamp(int (256.*(1.-p)),1,255))
                let rec extend () =
                    xs.Add(r.Integer(0I,high))
                    if xs.Count=limit || r.Word() &&& 255UL < cutoff then
                        attempt Continuation (xs.ToArray()) |> ignore
                    elif xs.Count=best.Length+8 then
                        let prefix = tape (xs.ToArray())
                        prefix[prefix.Length-1] <- Bit true
                        evaluate prefix false true |> ignore
                    else extend ()
                extend ()
            for i in 0..best.Length-1 do
                for delta in 1I..5I do
                    replace Inspect i (best[i]+delta) |> ignore
                    replace Inspect i (best[i]-delta) |> ignore
        for i in 0..best.Length-1 do
            if best[i]<=10I then replace Inspect i 0I |> ignore
        if pair then attempt Reduce [|0I;0I|] |> ignore
        let mutable early = false
        let mutable afterDelete = false
        let mutable groupsFirst = false
        repeat (fun () ->
            let start = best
            if early then binary()
            if pair then duplicates()
            elif groupsFirst then
                duplicates()
                deleteSpans()
                if best.Length<start.Length then groupsFirst <- false
            else
                deleteSpans()
                let beforeGroups = best
                duplicates()
                groupsFirst <- start.Length=best.Length && beforeGroups<>best
            if afterDelete then binary()
            if minimum>0 then attempt Reduce (Array.create minimum 0I) |> ignore
            let zero () =
                for i in 0..best.Length-1 do replace Reduce i 0I |> ignore
            if pair then zero() else repeat zero
            if pair then
                if attempt Reduce (Array.sort best) then
                    for i in 0..1 do replace Reduce i 0I |> ignore
                let tail = best[1]
                if improvements < 500 && not (Seq.exists (fun (xs:bigint[]) -> xs[0]=tail) seen.Keys) then
                    for _ in 1..2 do evaluate [|Number tail|] false true |> ignore
            elif best.Length>1 then
                attempt Reduce (Array.sort best) |> ignore
                chunks()
            let before = best
            if not early && not afterDelete then binary()
            afterDelete <- minimum>1 && start.Length>minimum && best.Length=minimum && before<>best
            early <- start.Length=best.Length && best.Length>1 && not (obj.ReferenceEquals(before,best))
            repeat (fun () ->
                for i in 0..best.Length-1 do
                    let mutable a,b = 0I,best[i]
                    while b-a>1I do
                        let mid = (a+b)/2I
                        if replace Reduce i mid then b <- mid else a <- mid)
            offset()
            if pair || (best.Length>=2 && Array.sum best>high) then coordinated()
            elif best.Length>0 then redistribute()
            probe())
        tape best
