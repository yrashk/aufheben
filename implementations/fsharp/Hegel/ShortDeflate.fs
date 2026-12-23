namespace Hegel.FSharp

open System
open System.IO

// Single-block V1 writer following miniz_oxide 0.8.9 (LICENSE.miniz) and RFC 1951.
module internal ShortDeflate =
    let private lengths = [|3;4;5;6;7;8;9;10;11;13;15;17;19;23;27;31;35;43;51;59;67;83;99;115;131;163;195;227;258|]
    let private distances = [|1;2;3;4;5;7;9;13;17;25;33;49;65;97;129;193;257;385;513;769;1025;1537;2049;3073;4097;6145|]
    let private order = [|16;17;18;0;8;7;9;6;10;5;11;4;12;3;13;2;14;1;15|]
    let private slot table x = Array.findIndexBack (fun v -> v <= x) table

    let private widths minimum limit symbols =
        let counts = Seq.countBy id symbols |> Seq.toList
        let size = List.fold (fun n (i,_) -> max n (i+1)) minimum counts
        let sizes = Array.zeroCreate size
        let rec merge serial queue =
            match List.sort queue with
            | [] -> ()
            | [_,_,[i]] -> sizes[i] <- 1
            | [_] -> ()
            | (a,_,xs)::(b,_,ys)::tail ->
                let group = xs @ ys
                for i in group do sizes[i] <- sizes[i]+1
                merge (serial+1) ((a+b,serial,group)::tail)
        counts |> List.map (fun (i,n) -> n,i,[i]) |> merge size
        if Array.max sizes > limit then
            // Clamp depths, then free one excess slot per split and removal.
            let bins = Array.zeroCreate (limit+1)
            let mutable occupied = 0
            for width in sizes do
                if width > 0 then
                    let k = min width limit
                    bins[k] <- bins[k]+1
                    occupied <- occupied + (1 <<< (limit-k))
            for _ in 1 .. occupied - (1 <<< limit) do
                bins[limit] <- bins[limit]-1
                let mutable k = limit-1
                while bins[k]=0 do k <- k-1
                bins[k] <- bins[k]-1
                bins[k+1] <- bins[k+1]+2
            let mutable w = limit
            for i,_ in List.sortBy (fun (i,n) -> n,i) counts do
                while bins[w]=0 do w <- w-1
                sizes[i] <- w
                bins[w] <- bins[w]-1
        sizes

    let private codes (sizes:int[]) =
        let result = Array.zeroCreate sizes.Length
        let mutable next = 0
        for w in 1..Array.max sizes do
            next <- next <<< 1
            for i in 0..sizes.Length-1 do
                if sizes[i]=w then
                    for j in 0..w-1 do
                        result[i] <- 2*result[i]+((next >>> j) &&& 1)
                    next <- next+1
        result

    let private runs (sizes:int[]) =
        let mutable i = 0
        [| while i<sizes.Length do
               let start,w = i,sizes[i]
               while i<sizes.Length && sizes[i]=w do i <- i+1
               let mutable n = i-start
               if w>0 then
                   yield w,0,0
                   n <- n-1
               while n>=3 do
                   let k = min n (if w>0 then 6 else 138)
                   if w>0 then yield 16,k-3,2
                   elif k<=10 then yield 17,k-3,3
                   else yield 18,k-11,7
                   n <- n-k
               for _ in 1..n do yield w,0,0 |]

    let private tokens (data:byte[]) =
        // Byte zero is the envelope tag. The first body byte is the empty chain.
        let prior = Array.zeroCreate<int> data.Length
        let heads = Collections.Generic.Dictionary<int,int>()
        for i in 2 .. data.Length-3 do
            let key = ((int data[i] <<< 10) ^^^ (int data[i+1] <<< 5) ^^^ int data[i+2]) &&& 32767
            prior[i] <- snd (heads.TryGetValue key)
            heads[key] <- i
        // A suffix match spends the whole probe even for a short match.
        let longest i initial =
            let limit = min 258 (data.Length-i)
            let rec probe groups k j n d =
                if groups=0 || n>=limit || prior[j]=0 then n,d
                else
                    let next = prior[j]
                    if data[i+n-1]=data[next+n-1] && data[i+n]=data[next+n] then
                        let mutable len = 0
                        while len<limit && data[i+len]=data[next+len] do len <- len+1
                        if len>n then probe (groups-1) 3 next len (i-next)
                        else probe (groups-1) 3 next n d
                    elif k=1 then probe (groups-1) 3 next n d
                    else probe groups (k-1) next n d
            probe (if initial<32 then 43 else 11) 3 i initial 0
        let mutable i = 1
        [| while i<data.Length do
               let mutable n,d = longest i 2
               let mutable lazyMatch = true
               while lazyMatch && d>0 && n<128 do
                   let longer,offset = longest (i+1) n
                   if offset=0 then lazyMatch <- false
                   else
                       yield int data[i],0,0
                       i <- i+1
                       n <- longer
                       d <- offset
               if d=0 then
                   yield int data[i],0,0
                   i <- i+1
               else
                   yield 257+slot lengths n,n,d
                   i <- i+n
           yield 256,0,0 |]

    let pack (data:byte[]) =
        use output = new MemoryStream()
        let mutable bits,used = 0,0
        let emit x width =
            bits <- bits ||| (x <<< used)
            used <- used+width
            while used>=8 do
                output.WriteByte(byte bits)
                bits <- bits >>> 8
                used <- used-8
        output.WriteByte(1uy)
        output.WriteByte(120uy)
        output.WriteByte(156uy)
        let items = tokens data
        let lit,dist =
            if data.Length-1<48 then
                emit 3 3
                let lit = Array.init 288 (fun i -> if i<144 then 8 elif i<256 then 9 elif i<280 then 7 else 8)
                lit,Array.create 32 5
            else
                let lit = widths 257 15 (items |> Seq.map (fun (v,_,_) -> v))
                let dist = widths 1 15 (seq { for _,_,d in items do if d>0 then yield slot distances d })
                let packed = runs (Array.append lit dist)
                let sizes = widths 19 7 (packed |> Seq.map (fun (v,_,_) -> v))
                let table = codes sizes
                let count = max 4 (1+Array.findIndexBack (fun i -> sizes[i]>0) order)
                emit 5 3
                emit (lit.Length-257) 5
                emit (dist.Length-1) 5
                emit (count-4) 4
                for i in 0..count-1 do emit sizes[order[i]] 3
                for v,x,w in packed do
                    emit table[v] sizes[v]
                    emit x w
                lit,dist
        let literals,offsets = codes lit,codes dist
        for v,n,d in items do
            emit literals[v] lit[v]
            if d>0 then
                let i,j = v-257,slot distances d
                emit (n-lengths[i]) (if i=28 then 0 else max 0 (i/4-1))
                emit offsets[j] dist[j]
                emit (d-distances[j]) (max 0 (j/2-1))
        if used>0 then output.WriteByte(byte bits)
        let mutable a,b = 1,0
        for i in 1..data.Length-1 do
            a <- (a+int data[i])%65521
            b <- (b+a)%65521
        for v in [b >>> 8;b;a >>> 8;a] do output.WriteByte(byte v)
        Some(if output.Length<int64 data.Length then output.ToArray() else data)
