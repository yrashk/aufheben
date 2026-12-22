# A completed choice tree is cached. Interrupted callbacks are visible
# on every attempt, including repeated deletions of the same child.
function probeclone!(p,trace,values,eligible=false)
    e = event!(Case(nothing,values;strict=true),p,"shrink")
    failed = e["verdict"] == "fail"
    e["accepted"] = eligible && failed
    push!(trace,e)
    failed
end

function chainvalues(xs,depth)
    values = Any[xs...]
    for _ in 1:depth
        values = Any[CloneRecord(values)]
    end
    values
end

function schedule!(current,passes)
    while true
        improved,idle = Function[],Function[]
        for step in passes
            previous = current()
            step()
            push!(previous == current() ? idle : improved,step)
        end
        isempty(improved) && return
        passes = append!(improved,idle)
    end
end

function reduceclones!(p,trace,r,nodes)
    if length(nodes)==2 && all(n->n["type"]=="clone" && length(n["value"])==1 &&
            n["value"][1]["type"]=="integer",nodes)
        return siblingclones!(p,trace,r,nodes)
    end
    depth = 0
    while length(nodes)==1 && nodes[1]["type"]=="clone"
        nodes = nodes[1]["value"]
        depth += 1
    end
    depth > 0 && length(nodes) in (1,2) && all(n->n["type"]=="integer",nodes) ||
        throw(ArgumentError("unsupported clone shrink schedule"))
    probe(xs,level,eligible) = probeclone!(p,trace,chainvalues(xs,level),eligible)
    chainvalues(reduceleaf!(probe,nodes,r,depth),depth)
end

function reduceleaf!(probe,nodes,r,depth;child=false)
    # Normalize to small signed distances, retaining arbitrary precision
    # for offsets, sums and the serialized values.
    bounds = [n["constraints"] for n in nodes]
    a,b = big(bounds[1]["min_value"]),big(bounds[1]["max_value"])
    pair = length(nodes)==2
    pair && bounds[1]!=bounds[2] && !(a==0 && bounds[2]["min_value"]==0) &&
        throw(ArgumentError("unsupported child bounds"))
    origin = clamp(big(0),a,b)
    direction = b < 0 ? -1 : 1
    restore(x) = canonical(origin + direction*big(x))
    lo,hi = b<0 ? (0,Int(b-a)) : (Int(a-origin),Int(b-origin))
    second = pair && origin==0 ? Int(bounds[2]["max_value"]) : hi
    upper(i) = i==1 ? hi : second
    best = Int[direction*(big(n["value"])-origin) for n in nodes]
    checkpoint = best
    changed,outcomes = Set{Int}(),Dict(best=>true)
    function attempt(xs,mode=:reduce)
        all(lo <= x <= upper(i) for (i,x) in enumerate(xs)) || return false
        lower = better(xs,best)
        !lower && mode==:reduce && return false
        # Only failed improvements change the incumbent. Inspections
        # cache failures that can later be adopted without a new callback.
        if mode==:continuation || !haskey(outcomes,xs)
            mode==:probe && spawn!(r)
            failed = probe(restore.(xs),depth,lower && mode!=:inspect)
            outcomes[xs] = failed
        else
            failed = outcomes[xs]
        end
        ok = lower && mode!=:inspect && failed
        if ok
            best = xs
            union!(changed,findall(best .!= checkpoint))
        end
        ok
    end
    replaceat(i,x,mode=:reduce) = best[i]==x || attempt(setindex!(copy(best),x,i),mode)
    paired = min(-lo,hi)
    position(x) = abs(x)<=paired ? Int(rank(x)) : abs(x)+paired
    at(j) = j<=2*paired ? (isodd(j) ? (j+1)÷2 : -(j÷2)) : (hi > -lo || lo==0 ? j-paired : paired-j)
    function neighbor(i,delta,anchor=best[i])
        j = position(anchor)+delta
        0<=j<=upper(i)-lo && replaceat(i,at(j),:probe)
    end
    function offset!()
        active = [i for i in changed if best[i]!=0]
        length(active)>1 || return
        base = best
        offset = minimum(abs(base[i]) for i in active)
        for factor in (lo<0 ? (1,-1) : (1,))
            search!(k->k<=offset && attempt([i in active ? factor*(x-sign(x)*k) : x
                                           for (i,x) in enumerate(base)]))
        end
        empty!(changed)
        checkpoint = best
    end
    function binary!()
        while true
            before = best
            for i in eachindex(best)
                function lower(v)
                    if replaceat(i,v) || (v>0 && replaceat(i,-v))
                        offset!()
                        return true
                    end
                    false
                end
                minimize!(() -> abs(best[i]),lower,v->replaceat(i,best[i]<0 ? -v : v))
            end
            before==best && return
        end
    end
    function bisect!()
        while true
            before = best
            for i in eachindex(best)
                left,right = 0,direction<0 ? 0 : best[i]
                while right-left>1
                    mid = left+(right-left)÷2
                    if replaceat(i,mid)
                        right = mid
                    else
                        left = mid
                    end
                end
            end
            before==best && return
        end
    end
    function shorten!()
        for i in eachindex(best)
            neighbor(i,1)
            replaceat(i,at(upper(i)-lo),:probe)
        end
    end
    function mutateleaf!()
        for (i,x) in enumerate(best), k in 1:5
            neighbor(i,k,x)
            neighbor(i,-k,x)
        end
    end
    function delete!(level)
        level==0 && return
        for _ in 1:9
            probe(Any[],level,false)
        end
    end
    function scalar!()
        function individual!()
            bisect!()
            x = best[1]
            x!=0 && replaceat(1,x-sign(x),:inspect)
        end
        schedule!(() -> best,Function[()->replaceat(1,0),()->delete!(depth),
                  ()->best[1]<0 && replaceat(1,-best[1]),binary!,bisect!,individual!,shorten!,mutateleaf!])
    end
    function pair!()
        function groups!()
            while best[1]==best[2] && best[1]!=0
                before = best
                group(v) = attempt([v,v])
                group(0)
                x = best[1]
                d = x<0 ? -1 : 1
                search!(k->group(d*(abs(x)>>k)))
                for step in (2,1)
                    best[1]!=0 && search!(k->group(best[1]-d*k*step))
                end
                before==best && break
            end
        end
        function trivial!()
            while true
                before = best
                replaceat(1,0)
                replaceat(2,0)
                before==best && return
            end
        end
        function reorder!()
            x,y = best
            rank(y)>=rank(x) && return
            if x<=second
                attempt([y,x])
            else
                for _ in 1:2
                    attempt([y,min(1,second)],:continuation) && break
                end
            end
        end
        function cut(xs)
            !isempty(xs) && xs[1]>hi && (xs=[min(1,hi)])
            probe(restore.(xs),depth,false)
        end
        function deletions!()
            cut(Int[])
            cut(best[2:2])
            cut(best[1:1])
            for width in 8:-1:1
                cut(best[width+1:end])
            end
        end
        function signs!()
            for i in 1:2
                replaceat(i,0)
                best[i]<0 && replaceat(i,-best[i])
            end
        end
        function transfer!()
            while true
                x,y = best
                (x==0 || attempt([0,x+y])) && return
                left,right = 0,abs(x)
                while right-left>1
                    mid = left+(right-left)÷2
                    v = mid*sign(x)
                    if attempt([v,x+y-v])
                        right = mid
                    else
                        left = mid
                    end
                end
                best==[x,y] && return
            end
        end
        function together!()
            x,y = best
            d = x<0 ? 1 : -1
            search!(k->k<=abs(x) && attempt([x+d*k,y+d*k]))
        end
        function bump!()
            x,y = best
            j = position(x)
            j==0 && return
            x<0 && attempt([-x,-y])
            for v in unique([0,at(j-1)])
                attempt([v,y])
                attempt([v,0])
                any(k->k<=second-lo && attempt([v,at(k)]),position(y) .+ (1,2,4)) && continue
                for k in (1,2,4,8,16,32,64,128)
                    k>second-lo && break
                    attempt([v,at(k-1)])
                    attempt([v,at(k)])
                end
                attempt([v,at(second-lo)])
            end
        end
        zero!() = (attempt([0,0]); trivial!())
        schedule!(() -> best,Function[groups!,trivial!,reorder!,deletions!,zero!,signs!,
                  binary!,bisect!,offset!,transfer!,together!,bump!,shorten!,mutateleaf!])
    end
    function visit(level)
        level==depth && return pair ? pair!() : scalar!()
        function descend!()
            while true
                before = best
                visit(level+1)
                best==before && return
            end
        end
        schedule!(() -> best,Function[()->delete!(level),()->probe(Any[],level+1,false),descend!])
    end
    visit(child ? depth : 0)
    restore.(best)
end

# Root siblings are consumed in creation order. The program independently
# decides which child to read first, including when the second read overruns.
function siblingclones!(p,trace,r,nodes)
    p["steps"][1:2] == [["clone",0],["clone",0]] ||
        throw(ArgumentError("unsupported sibling creation schedule"))
    leaves = [only(n["value"]) for n in nodes]
    bounds = [n["constraints"] for n in leaves]
    best = Tuple(n["value"] for n in leaves)
    outcomes = Dict{Tuple,Bool}(best=>true)
    records(pair) = Any[CloneRecord(v===nothing ? Any[] : Any[v]) for v in pair]
    function structural!(firstpass)
        a,b = best
        donor = b
        if firstpass
            lo,hi = bounds[1]["min_value"],bounds[1]["max_value"]
            if !(lo<=b<=hi)
                donor = clamp(0,lo,hi)
                source = clamp(0,bounds[2]["min_value"],bounds[2]["max_value"])
                b==source || (donor += Int(donor<hi)-Int(donor==hi && hi>lo))
            end
        end
        if !any(pair->pair[1]==donor,keys(outcomes))
            for _ in 1:2
                probeclone!(p,trace,records((b,)))
            end
        end
        a==b && probeclone!(p,trace,records((nothing,nothing)))
        for pair in ((nothing,nothing),(nothing,b),(a,nothing))
            probeclone!(p,trace,records(pair))
        end
    end
    function descend!()
        for i in 1:2
            splice(v) = Base.setindex(best,v,i)
            function probe(xs,level,eligible)
                pair = splice(isempty(xs) ? nothing : only(xs))
                haskey(outcomes,pair) && return outcomes[pair]
                failed = probeclone!(p,trace,records(pair),eligible)
                isempty(xs) || (outcomes[pair] = failed)
                failed
            end
            leaf = merge(leaves[i],Object("value"=>best[i]))
            best = splice(only(reduceleaf!(probe,[leaf],r,1;child=true)))
        end
    end
    structural!(true)
    original = best
    while true
        previous = best
        descend!()
        previous==best && break
    end
    if original!=best
        descend!()
        structural!(false)
    end
    records(best)
end
