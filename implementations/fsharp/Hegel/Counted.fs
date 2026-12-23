namespace Hegel.FSharp

open System.Collections.Generic

// Reduce a length followed by that many integers. The property determines
// the first failing length and receives every completed candidate.
module internal Counted =
    let bound maximum sized n = if sized then maximum / max 1 n else maximum
    let private zeros n = Array.init (n+1) (fun i -> if i=0 then n else 0)
    let private set i x (xs:int[]) = Array.updateAt i x xs
    let private replace x y = Array.map (fun v -> if v=x then y else v)
    let private duplicates (xs:int[]) =
        xs |> Array.distinct |> Array.filter (fun x ->
            x<>0 && (xs |> Array.filter ((=) x) |> Array.length) > 1)
    let private tape (xs:int[]) = Array.map (fun (v:int) -> Number(bigint v)) xs

    let reduce (stream:Stream) (hi,sized) (initial:int[]) evaluate =
        let n = initial[0]
        let limit = bound hi sized
        let seen = HashSet<int[]>(HashIdentity.Structural)
        seen.Add initial |> ignore
        let probe extra eligible (prefix:int[]) =
            let xs =
                if extra=0 then prefix
                else
                    // Allocate a child even if no extra draw is needed.
                    let child = stream.Spawn()
                    let upper = bigint (limit prefix[0])
                    let count = min extra (prefix[0]+1-prefix.Length)
                    Array.append prefix (Array.init count (fun _ -> int (child.Integer(0I,upper))))
            seen.Add xs |> ignore
            evaluate (tape xs) eligible (xs.Length<=xs[0])
        let inspect extra xs = probe extra false xs |> ignore
        let attempt eligible xs =
            if not (seen.Contains xs) then
                let failed = probe 0 eligible xs
                if eligible && not failed then invalidOp "Expected count-only predicate"
        let empty () =
            if n>10 then
                // The coarse pass probes small elements before duplicate
                // groups are lowered in first-occurrence order.
                initial |> Array.iteri (fun i x ->
                    if x>0 && x<=10 then inspect 0 (set i 0 initial))
                let mutable best = initial
                for x in duplicates initial |> Seq.takeWhile ((<>) n) do
                    best <- replace x 0 best
                    attempt true best
                attempt true [|0|]
            for _ in 1..(if n>10 then 2 else 1) do
                if hi>0 then inspect 16 [|1|]
                if hi>1 then inspect 16 [|hi|]
                for _ in 1..6 do
                    for k in 2..min hi 6 - 1 do
                        if k<>n then inspect 0 [|k|]
            [|0|]
        let many m upper (prefix:int[]) =
            let mutable best = prefix
            let mutable changed = true
            while changed do
                let before = best
                for x in duplicates before do
                    if x=m then
                        for k in [m/2;m-2;m-1] do
                            attempt false (replace m k best[..k])
                    if duplicates best[1..] |> Array.contains x then
                        best <- Array.append [|m|] (replace x 0 best[1..])
                        attempt true best
                changed <- before<>best
            for i in 1..m do
                best <- set i 0 best
                attempt true best
            for i in max 1 (m-8)..m-1 do
                let shorter = (zeros (m-1))[..i]
                if not (seen |> Seq.exists (fun xs -> xs.Length>i && xs[..i]=shorter)) then
                    attempt false shorter
            // Integer search and suffix deletion, then redistribute the count.
            let rec highBit x = if 2*x>m then x else highBit (2*x)
            for k in [1;m-highBit 1;m/2;m/3;m/5;m/7;m/10;m-2;m-1] do
                if k>0 then attempt false (zeros k)
            for i in 0..min 8 m - 1 do
                let mutable k = m/2
                while k<m do
                    if i=0 then attempt false (zeros k)
                    elif i<=k && m-k<=upper then attempt false (set i (m-k) (zeros k))
                    k <- max (k+1) ((m+k)/2)
            for i in 1..min 4 m - 1 do
                for x in [2;4;3;7;8;upper] do
                    if x<=upper then attempt false (set i x (zeros (m-1)))
        let sweep m upper changed (current:int array) =
            let start = if m=1 then current[1]+1 else 1
            for _ in 1..(if changed then 2 else 1) do
                if m<hi then inspect 16 (set 0 (m+1) current)
                if m+1<hi then inspect 16 (set 0 hi current)
                for i in 1..m do
                    for x in [min start upper;upper] do
                        let xs = set i x current
                        if not (seen.Contains xs) then inspect 16 xs
                for _ in 1..6 do
                    for d in 1..5 do
                        let k = m+d
                        if k<=hi then
                            if d<>1 && k<>hi && (k<>n || changed) then
                                inspect 0 (set 0 k current)
                            if limit k<>upper then
                                for _ in 1..5 do inspect m [|k|]
                        if m>=3 && m>d then attempt false (zeros (m-d))
                    for i in 1..m do
                        for x in start..min (start+4) upper do attempt false (set i x current)
            current
        if n=0 || n>10 || probe 0 false [|0|] then tape (empty())
        else
            if hi>10 then invalidOp "Unsupported positive count reduction"
            // Retry each shorter passing or rejected count with fresh suffixes.
            let rec find m =
                let prefix = set 0 m initial[..m]
                if m=n || probe 0 true prefix then m,prefix
                else
                    for _ in 1..3 do inspect 16 [|m|]
                    find (m+1)
            let m,best = find 1
            let upper = limit m
            let current =
                if m=1 && best[1]>0 then
                    if probe 0 false [|1;0|] then zeros m
                    else
                        let x = best[1]
                        if x>1 && x<>n then
                            for _ in 1..2 do inspect 0 [|x|]
                        if x>1 then attempt true [|1;1|]
                        [|1;1|]
                else
                    for i in 1..m do attempt false (set i 0 best)
                    zeros m
            if m=2 then
                if best[1]=2 then attempt false [|1;1|]
                if best[1]<>0 && best[2]<>0 then attempt true (zeros 2)
                for x in [0;1;2;4;3;7;8;upper] do
                    if x<=upper then attempt false [|1;x|]
            elif m>=3 then many m upper best
            sweep m upper (best <> current) current |> tape
