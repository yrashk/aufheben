namespace Hegel.FSharp

module internal Recursion =
    exception private Overflow

    // Retain observed branch arity across retries of one draw.
    let draw (leaf:Generator<'T>) (extend:Generator<'T> -> Generator<'T>) depth limit (tc:TestCase) =
        let grow = 0.95
        let mutable children,branches,leaves = 0,0,0
        let mutable active = true
        let arity () = (0.5+float children)/(0.25+float branches)
        let coin p =
            tc.Span("bool",fun () -> if p=0. then tc.ForcedTreeStop(p) else tc.Boolean(p,None,false))
        let target = if limit>=2 && coin 0.75 then tc.TargetSize limit else 1

        let rec attempt index retries =
            if index>=9 then raise Interrupted
            leaves <- 0
            let budget = max 1 (target >>> index)
            let price n = min grow (float(n-1)/(float n * max 1. (arity()+float index) - 1.))
            let initial = price (max 2 budget)
            let profile tail =
                let next n = 1.-grow+grow*arity()*n
                let rec find level low high =
                    if high<float budget && level<min 4096 depth && next high-high>=1e-9 then
                        find (level+1) high (next high)
                    elif high<=float budget then level,grow,high
                    elif low>=float budget then level,tail,low
                    else level,tail+(grow-tail)*((float budget-low)/(high-low)),float budget
                if depth=0 then 0,tail,1.
                else
                    let low = (1.-tail)/(1.-tail*arity())
                    find 0 low (next low)
            let probability level =
                if level>=depth then 0.
                elif budget=1 then price 2
                else
                    let tail = price 2
                    let boundary,middle,_ = profile tail
                    if level<boundary then grow elif level=boundary then middle else tail
            let rec subtree level =
                if not (coin (probability level)) then
                    leaves <- leaves+1
                    if leaves>limit then raise Overflow
                    leaf.Generate tc
                else
                    let mutable count = 0
                    let child = Generator("recursive",fun owner ->
                        if not active || not (obj.ReferenceEquals(owner,tc)) then invalidOp "Expired subtree"
                        count <- count+1
                        subtree (level+1))
                    let value = (extend child).Generate tc
                    children <- children+count
                    branches <- branches+1
                    value
            match (try Some (subtree 0) with Overflow -> None) with
            | None -> attempt (index+1) retries
            | Some _ when leaves>limit -> attempt (index+1) retries
            | Some value ->
                let retry =
                    if budget=1 then price 2 - initial > 0.05
                    else
                        let _,_,reachable = profile 0.
                        2L*int64 leaves<int64 budget && float budget<=2.*reachable
                if tc.Retry(retry,retries>=2) then attempt (index+1) (retries+1) else value
        try attempt 0 0
        finally active <- false

type RecursiveGenerator<'T> internal (leaf:Generator<'T>,extend,depth,leaves) =
    inherit Generator<'T>("recursive",Recursion.draw leaf extend depth leaves)
    do
        if depth<0 then invalidArg "depth" "Negative recursion depth"
        if leaves<1 then invalidArg "leaves" "At least one leaf required"
    member _.MaxDepth n = RecursiveGenerator(leaf,extend,n,leaves)
    member _.MaxLeaves n = RecursiveGenerator(leaf,extend,depth,n)
