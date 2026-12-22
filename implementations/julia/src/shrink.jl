# Deterministic passes for scalar thresholds and nonnegative list sums.
function search!(attempt)
    k = 1
    while attempt(k)
        k = k < 5 ? k+1 : k*2
    end
    if k > 5
        a = k ÷ 2
        while k-a > 1
            mid = (a+k) ÷ 2
            if attempt(mid)
                a = mid
            else
                k = mid
            end
        end
    end
end

function divisors(n)
    ds = Int[]
    for d in 2:1000
        d*d > n && break
        if n % d == 0
            push!(ds,d)
            while n % d == 0
                n ÷= d
            end
        end
    end
    n > 1 && push!(ds,n)
    ds
end

function minimize!(current,attempt,prefix)
    attempt(0)
    attempt(1)
    initial = current()
    size = ndigits(initial,base=2,pad=0)
    search!(k->k < size && attempt(initial % (1 << (size-k))))
    base = current()
    if base > 255
        attempt(base >> (ndigits(base, base=2)-8))
        attempt(base % 256)
    end
    while current() > 0
        before = current()
        search!(k->attempt(before >> k))
        for d in (3,5,7,10)
            current() >= d && attempt(current() ÷ d)
        end
        for d in divisors(current())
            d > 7 && attempt(current() ÷ d)
        end
        for radix in (10,2)
            n,power = current(),radix
            while power < n && n % power == 0
                if (n ÷ power) % radix != 0
                    attempt(power)
                    break
                end
                power *= radix
            end
        end
        for step in (2,1)
            base = current()
            search!(k->base >= k*step && attempt(base-k*step))
        end
        before == current() && break
    end
    distance = current()
    bits = ndigits(distance, base=2)
    keep, step = 2, 1
    while bits > 8 && keep < bits
        prefix(distance >> (bits-keep)) && break
        keep >= 8 && ispow2(keep) && (step = keep ÷ 2)
        keep += step
    end
end

rank(x) = 2*abs(Int128(x))-(x>0)
better(xs,ys) = length(xs) == length(ys) ? isless(rank.(xs),rank.(ys)) : length(xs) < length(ys)

function shrink!(p,trace,r)
    lists = p["kind"] == "list"
    lo,hi = p["lo"],p["hi"]
    limit = get(p,"maximum",0)
    required = get(p,"minimum",0)
    fixed = lists && required == limit
    q = probability(required,limit)
    best = Int[n["value"] for n in last(trace)["choice_nodes"] if n["type"] == "integer"]
    coarse = !lists && lo == 0 && first(best) <= 10
    reflected = !lists && hi < 0
    origin = lists ? 0 : clamp(0,lo,hi)
    restore(x) = reflected ? origin-x : origin+x
    lo,hi = reflected ? (0,hi-lo) : (lo-origin,hi-origin)
    best = reflected ? origin .- best : best .- origin
    checkpoint = best
    changed,seen = Set{Int}(),Set([best])

    function nodes(xs)
        ns = Object[]
        for (i,x) in enumerate(xs)
            lists && !fixed && push!(ns,boolnode(q,true,i<=required))
            push!(ns,intnode(p["lo"],p["hi"],restore(x)))
        end
        lists && !fixed && push!(ns,boolnode(q,false,length(xs)==limit))
        ns
    end
    valuesof(xs) = Any[n["value"] for n in nodes(xs)]
    function event(xs,phase)
        draws = lists ? [xs] : p["kind"] == "affine" ? [p["offset"]+p["scale"]*restore(xs[1])] : [restore(xs[1])]
        Object("phase"=>phase,"draws"=>draws,"verdict"=>verdict(p,draws),
               "choice_nodes"=>(phase == "unreported" ? nothing : nodes(xs)))
    end
    for _ in 1:5
        push!(trace,event(best,"unreported"))
    end
    function attempt(xs,mode=:reduce)
        length(xs)<required && return false
        lower = better(xs,best)
        !lower && mode == :reduce && return false
        e = event(xs,"shrink")
        ok = lower && mode != :inspect && e["verdict"] == "fail"
        if xs ∉ seen || mode == :continuation
            mode == :probe && spawn!(r)
            push!(seen,xs)
            e["accepted"] = ok && !(coarse && first(xs) == 0)
            push!(trace,e)
        end
        if ok
            best = xs
            if length(best) == length(checkpoint)
                union!(changed,findall(best .!= checkpoint))
            else
                empty!(changed)
            end
        end
        ok
    end
    function replaceat(i,x,mode=:reduce)
        x == best[i] && return true
        lo <= x <= hi || return false
        xs = copy(best)
        xs[i] = x
        attempt(xs,mode)
    end
    function byindex(i,delta,mode=:inspect,anchor=best[i])
        paired = min(-Int128(lo),hi)
        distance = abs(Int128(anchor))
        j = (distance <= paired ? rank(anchor) : distance+paired) + delta
        if 0 <= j <= Int128(hi)-lo
            value = j <= 2*paired ? (isodd(j) ? (j+1)÷2 : -(j÷2)) :
                                    (hi > -Int128(lo) ? j-paired : paired-j)
            replaceat(i,Int(value),mode)
        end
    end

    function offset!()
        active = filter(i->best[i]>0,changed)
        if length(active)>1
            base = best
            offset = minimum(base[i] for i in active)
            search!(k->k <= offset && attempt([i in active ? x-k : x for (i,x) in enumerate(base)]))
            empty!(changed)
            checkpoint = best
        end
    end
    function binary!()
        while true
            local old = best
            for i in eachindex(best)
                function lower(v)
                    if replaceat(i,v) || (v>0 && replaceat(i,-v))
                        offset!()
                        return true
                    end
                    false
                end
                minimize!(() -> abs(best[i]),lower,v -> replaceat(i,best[i] < 0 ? -v : v))
            end
            old == best && break
        end
    end

    function reducegroup!(places)
        group(v) = v >= 0 && attempt([i in places ? v : x for (i,x) in enumerate(best)])
        group(0)
        base = best[first(places)]
        search!(k -> group(base >> k))
        for step in (2,1)
            search!(k -> group(best[first(places)]-k*step))
        end
    end

    function delete_spans!()
        while true
            local old = best
            k,previous = 0,0
            while k < 2*length(best)
                i = 1+k÷2
                shorter = deleteat!(copy(best),i)
                if length(shorter)>=required
                    attempt(shorter)
                elseif previous != i
                    previous = i
                    raw!(valuesof(shorter))
                end
                k += 1
            end
            old == best && break
        end
    end

    function duplicates!()
        if length(best)>1
            attempt(Int[])
            while true
                local snapshot = best
                for value in unique(snapshot)
                    places = findall(==(value),snapshot)
                    if value != 0 && length(places)>1
                        reducegroup!(places)
                        if 3 <= length(places) <= 8
                            for skip in places
                                any(i->best[i]!=value,places) && break
                                reducegroup!(filter(!=(skip),places))
                            end
                        end
                    end
                end
                best == snapshot && break
            end
        end
    end

    partials = Set{Vector{Object}}()
    function raw!(ts)
        xs = Int[]
        for (i,x) in enumerate(ts)
            if iseven(i)
                push!(xs,Int(x))
            elseif iszero(x) && length(xs)>=required
                attempt(xs)
                return
            end
        end
        ns = nodes(xs)
        partial = ns[1:end-1]
        isodd(length(ts)) && push!(partial,boolnode(q,true,length(xs)<required))
        for v in seen
            vs = nodes(v)
            length(vs) >= length(partial) && vs[1:length(partial)] == partial && return
        end
        for path in partials
            length(path)>length(partial) && path[1:length(partial)] == partial && return
        end
        push!(partials,partial)
        push!(trace,Object("phase"=>"shrink","draws"=>Any[],"choice_nodes"=>partial,
                           "verdict"=>"interrupted","accepted"=>false))
    end
    function chunks!()
        ts = valuesof(best)
        n = length(ts)
        for k in 5:-1:1, i in 1:n-k+1
            raw!(vcat(ts[1:i-1],ts[i+k:end]))
        end
        for k in n-1:-1:1, i in n-k:-1:1
            shorter = vcat(ts[1:i-1],ts[i+k:end])
            raw!(shorter)
            if i>1 && !iszero(ts[i-1])
                shorter[i-1] = ts[i-1] === true ? false : ts[i-1]-1
                raw!(shorter)
            end
        end
        required == length(best) == 2 && raw!(ts[3:end])
        ts = valuesof(best)
        k = length(ts)
        while k>0
            i = 1
            while i+k-1 <= length(ts)
                if iszero(ts[i])
                    i += 1
                else
                    copyts = copy(ts)
                    for j in i:i+k-1
                        copyts[j] = zero(ts[j])
                    end
                    forced = i+k-1 == length(ts) && length(best) == limit
                    forced |= any(j -> i <= 2*j-1 < i+k, 1:required)
                    forced || raw!(copyts)
                    i += k
                end
            end
            k ÷= 2
        end
    end
    function coordinated!()
        n = length(best)
        function two(i,x,j,y)
            xs = copy(best)
            xs[i],xs[j] = x,y
            attempt(xs)
        end
        # Transfer weight between nearby integers and lower pairs together.
        while true
            local start = best
            for gap in 1:min(n-1,7), i in n-gap:-1:1
                j = i+gap
                a,b = best[i],best[j]
                a <= hi-b && two(i,0,j,a+b) && continue
                left,right = 0,a
                while right-left > 1
                    mid = left+(right-left)÷2
                    delta = a-mid
                    if delta <= hi-b && two(i,mid,j,b+delta)
                        right = mid
                    else
                        left = mid
                    end
                end
            end
            best == start && break
        end
        for i in 1:n, j in i+1:min(n,i+3)
            x,y = best[i],best[j]
            search!(k -> k <= min(x,y) && two(i,x-k,j,y-k))
        end
        if fixed
            # Lower the first integer and immediately compensate in the next slot.
            a,b = best
            if a > 0
                for v in (0,a-1)
                    two(1,v,2,b)
                    any(k -> k <= hi-b && two(1,v,2,b+k), (1,2,4)) && continue
                    k = 1
                    while k <= min(128,hi)
                        two(1,v,2,k-1)
                        two(1,v,2,k)
                        k *= 2
                    end
                    two(1,v,2,hi)
                end
            end
            return
        end
        n < limit && attempt(best[1:end-1]) && return
        # Gaps now include continuation flags.
        for gap in 1:3, i in 1:n
            gap == 1 && attempt(best[1:i-1]) && return
            iszero(best[i]) && continue
            for v in unique([0,best[i]-1])
                if gap == 2
                    i == n && continue
                    b = best[i+1]
                    any(k -> k <= hi-b && two(i,v,i+1,b+k), (1,2,4)) && continue
                    k = 1
                    while k <= min(128,hi)
                        two(i,v,i+1,k-1)
                        two(i,v,i+1,k)
                        k *= 2
                    end
                    two(i,v,i+1,hi)
                else
                    xs = copy(best)
                    xs[i] = v
                    gap == 1 && attempt(xs)
                    stop = i+gap÷2
                    stop < n && attempt(xs[1:stop]) && return
                    if stop == n < limit
                        for _ in 1:3
                            raw!(vcat(valuesof(xs)[1:end-1],Any[true]))
                        end
                    end
                end
            end
        end
    end
    function redistribute!()
        if length(best) >= 2 && sum(Int128,best) > hi
            return coordinated!()
        end
        if length(best)>1
            while true
                local old = best
                for gap in 1:min(7,length(best)-1), i in length(best)-gap:-1:1
                    candidate = copy(best)
                    candidate[i+gap] += candidate[i]
                    candidate[i] = 0
                    attempt(candidate)
                end
                old == best && break
            end
        end
        1 < length(best) < limit && attempt(best[1:end-1])
        for k in 1:length(best)-1
            attempt(best[1:k])
        end
        for target in unique([0,last(best)-1])
            if target >= 0
                lowered = vcat(best[1:end-1],target)
                attempt(lowered)
                if length(best)<limit
                    for _ in 1:3
                        raw!(vcat(valuesof(lowered)[1:end-1],Any[true]))
                    end
                end
            end
        end
    end

    function bisect!()
        while true
            old = best
            for i in eachindex(best)
                a,b = 0,(reflected ? 0 : best[i])
                while b-a > 1
                    mid = a+(b-a)÷2
                    if replaceat(i,mid)
                        b = mid
                    else
                        a = mid
                    end
                end
            end
            old == best && break
        end
    end

    function scalar!()
        function mutate!()
            anchor = best[1]
            for d in 1:5
                byindex(1,d,:probe,anchor)
                byindex(1,-d,:probe,anchor)
            end
        end
        function individual!()
            bisect!()
            x = first(best)
            x != 0 && replaceat(1,x-sign(x),:inspect)
        end
        function shorten!()
            byindex(1,1,:probe)
            replaceat(1,hi > -Int128(lo) ? hi : lo,:probe)
        end
        # Bind deletion and individual minimization bisect independently.
        passes = Function[() -> replaceat(1,0), () -> best[1]<0 && replaceat(1,-best[1]),
                          binary!, bisect!, individual!, shorten!, mutate!]
        while true
            improved, idle = Function[], Function[]
            for step in passes
                previous = best[1]
                step()
                push!(previous == best[1] ? idle : improved, step)
            end
            isempty(improved) && return
            passes = append!(improved,idle)
        end
    end

    lists || scalar!()
    if lists
        for i in eachindex(best)
            best[i] <= 10 && replaceat(i,0,:inspect)
        end
    end
    if fixed
        required == 2 && lo == 0 || throw(ArgumentError("expected nonnegative pair"))
        attempt([0,0])
    end
    early = false
    afterdelete = false
    groups_first = false
    while lists
        original = best
        early && binary!()
        if fixed
            duplicates!()
        elseif lists
            if groups_first
                duplicates!()
                delete_spans!()
                length(best) < length(original) && (groups_first = false)
            else
                delete_spans!()
                before_groups = best
                duplicates!()
                groups_first = length(best) == length(original) && before_groups != best
            end
        end
        afterdelete && binary!()
        required>0 && attempt(zeros(Int,required))
        for i in eachindex(best)
            replaceat(i,0)
            best[i] < 0 && replaceat(i,-best[i])
        end
        if fixed
            if attempt(sort(best))
                for i in eachindex(best)
                    replaceat(i,0)
                end
            end
            tail = best[2]
            if !any(xs -> xs[1] == tail, seen)
                for _ in 1:2
                    push!(trace,Object("phase"=>"shrink","draws"=>Any[],"choice_nodes"=>nodes([tail]),
                                       "verdict"=>"interrupted","accepted"=>false))
                end
            end
        elseif lists && length(best)>1
            attempt(sort(best))
            chunks!()
        end
        before = best
        early || afterdelete || binary!()
        afterdelete = length(original)>required == length(best)>1 && before != best
        early = length(original) == length(best) > 1 && before != best
        bisect!()
        offset!()
        if fixed
            coordinated!()
        elseif lists && !isempty(best)
            redistribute!()
        end
        for i in eachindex(best)
            byindex(i,1,:probe)
            replaceat(i,hi > -Int128(lo) ? hi : lo,:probe)
        end
        if lists && 0 < length(best) < limit
            child = spawn!(r)
            extended = copy(best)
            while true
                push!(extended,integer!(child,lo,hi))
                if length(extended) == limit || !coin!(child,q)
                    attempt(extended,:continuation)
                    break
                elseif length(extended)==length(best)+8
                    partial = nodes(extended)
                    partial[end] = boolnode(q,true,false)
                    push!(trace,Object("phase"=>"shrink","draws"=>Any[],"choice_nodes"=>partial,
                                       "verdict"=>"interrupted","accepted"=>false))
                    break
                end
            end
        end
        for i in eachindex(best), delta in 1:5
            byindex(i,delta)
            byindex(i,-delta)
        end
        original == best && break
    end
    final = event(best,"final")
    push!(trace,final)
    Object("status"=>"fail","draws"=>final["draws"],"blob"=>blob(valuesof(best)))
end

# Shrink a counted sequence to zero or one element.
function shrink_counted!(p,trace,rng)
    initial = last(trace)["draws"]
    n,hi = first(initial),p["hi"]
    bound(k) = get(p,"sized",false) ? hi ÷ max(k,1) : hi
    function probe(xs,accepted=false)
        nodes = [intnode(0,i == 1 ? hi : bound(first(xs)),x) for (i,x) in enumerate(xs)]
        status = length(xs) == first(xs)+1 ? verdict(p,xs) : "interrupted"
        push!(trace,Object("phase"=>"shrink","accepted"=>accepted,"draws"=>xs,
                           "choice_nodes"=>nodes,"verdict"=>status))
    end
    for _ in 1:5
        push!(trace,Object("phase"=>"unreported","draws"=>initial,
                           "choice_nodes"=>nothing,"verdict"=>"fail"))
    end
    # Only a generated failure requires a reducer. A filter can remove
    # the lower endpoint or the entire failure window.
    empty = verdict(p,[0]) == "fail"
    single = !empty && verdict(p,[1,0]) == "fail"
    pair = !empty && !single && verdict(p,[2,0,0]) == "fail"
    triple = hi == 3 && n == 3 && !(empty || single || pair)
    if p["lo"] != 0 || (!empty && (hi > 10 || !(single || pair || triple)))
        throw(ArgumentError("unsupported counted minimum"))
    end
    if triple
        visited_tapes = Set{Tuple}([Tuple(initial)])
        function fresh(xs,accepted=false)
            Tuple(xs) in visited_tapes && return
            push!(visited_tapes,Tuple(xs))
            probe(xs,accepted)
        end
        probe([0])
        for k in 1:2
            fresh([k;initial[2:k+1]])
            for _ in 1:3
                child = spawn!(rng)
                xs = [k; [integer!(child,0,bound(k)) for _ in 1:k]]
                push!(visited_tapes,Tuple(xs))
                probe(xs)
            end
        end
        for i in 2:4
            fresh(setindex!(copy(initial),0,i))
        end
        # Try the count group again after reducing an equal pair of elements.
        tail = initial[2:4]
        while true
            if 3 in tail
                for k in 1:2
                    fresh([k; [x == 3 ? k : x for x in tail[1:k]]])
                end
            end
            duplicate = findfirst(x -> x != 0 && count(==(x),tail) > 1,tail)
            isnothing(duplicate) && break
            tail = replace(tail,tail[duplicate]=>0)
            fresh([3;tail],true)
        end
        all(>(0),tail) && fresh([3,0,0,last(tail)],true)
        fresh([3,0,0,0],true)
        # Skip a truncated deletion if a completed tape predicts overrun.
        any(xs -> xs[1] == 2 && xs[2] == 0,visited_tapes) || fresh([2,0])
        fresh([2,0,0])
        fresh([1,0])
        bound(3) >= 2 && fresh([1,2])
        for i in 2:3
            fresh(setindex!([2,0,0],1,i))
        end
        for i in 2:3, v in 2:bound(3)
            fresh(setindex!([2,0,0],v,i))
        end
        for vs in ((1,bound(3)),2:bound(3)-1), i in 2:4, v in vs
            fresh(setindex!([3,0,0,0],v,i))
        end
        push!(trace,event!(Case(nothing,Any[3,0,0,0]),p,"final"))
        return Object("status"=>"fail","draws"=>[3,0,0,0],"blob"=>blob([3,0,0,0]))
    end
    if pair
        a,b = initial[2:3]
        probe([0])
        probe([1,a])
        seen = Set([a])
        # Three random continuations follow the passing count of one.
        for _ in 1:3
            v = integer!(spawn!(rng),0,hi)
            push!(seen,v)
            probe([1,v])
        end
        n > 2 && probe([2,a,b],true)
        a != 0 && probe([2,0,b])
        b != 0 && probe([2,a,0])
        function shorter(v)
            (v > bound(2) || v in seen) && return
            push!(seen,v)
            probe([1,v])
        end
        a == 2 && shorter(1)
        a != 0 && b != 0 && probe([2,0,0],true)
        for v in (0,1,2,4,3,7,8,bound(2))
            shorter(v)
        end
        visited = [Set([0,a]),Set([0,b])]
        function change(i,v,extend)
            v in visited[i] && return
            push!(visited[i],v)
            extend && spawn!(rng)
            probe(i == 1 ? [2,v,0] : [2,0,v])
        end
        for _ in 1:(a+b == 0 ? 1 : 2)
            for k in unique([3,hi])
                3 <= k <= hi || continue
                child = spawn!(rng)
                probe([k; 0; 0; [integer!(child,0,bound(k)) for _ in 3:k]])
            end
            for i in 1:2, v in (1,bound(2))
                change(i,v,true)
            end
            for _ in 1:6
                for k in 3:min(7,hi)
                    if k != 3 && k != hi && !(k == n && a+b == 0)
                        probe([k,0,0])
                    end
                    if bound(k) != bound(2)
                        for _ in 1:5
                            child = spawn!(rng)
                            probe([k,integer!(child,0,bound(k)),integer!(child,0,bound(k))])
                        end
                    end
                end
                for i in 1:2, v in 1:min(bound(2),5)
                    change(i,v,false)
                end
            end
        end
        push!(trace,event!(Case(nothing,Any[2,0,0]),p,"final"))
        return Object("status"=>"fail","draws"=>[2,0,0],"blob"=>blob([2,0,0]))
    end
    if single
        x = initial[2]
        probe([0])
        n > 1 && probe([1,x],true)
        x != 0 && probe([1,0])
        known = Set([0,x])
        function element(v,extend)
            v in known && return
            push!(known,v)
            extend && spawn!(rng)
            probe([1,v])
        end
        # The cached zero element restarts the sweep if it improved x.
        for _ in 1:(x == 0 ? 1 : 2)
            for k in unique([2,hi])
                2 <= k <= hi || continue
                child = spawn!(rng)
                probe([k; 0; [integer!(child,0,bound(k)) for _ in 2:k]])
            end
            element(1,true)
            element(hi,true)
            for _ in 1:6
                for k in 2:min(6,hi)
                    if k != 2 && k != hi && !(k == n && x == 0)
                        probe([k,0])
                    end
                    # Changed element bounds trigger five attempts to
                    # continue within the two-choice incumbent.
                    if bound(k) != hi
                        for _ in 1:5
                            probe([k,integer!(spawn!(rng),0,bound(k))])
                        end
                    end
                end
                for v in 1:min(hi,5)
                    element(v,false)
                end
            end
        end
        push!(trace,event!(Case(nothing,Any[1,0]),p,"final"))
        return Object("status"=>"fail","draws"=>[1,0],"blob"=>blob([1,0]))
    end
    if n > 10
        # The coarse pass tests small elements, then the duplicate pass
        # simplifies equal choices together in first-occurrence order.
        for (i,x) in enumerate(initial)
            if 0 < x <= 10
                candidate = copy(initial)
                candidate[i] = 0
                probe(candidate)
            end
        end
        best = initial
        for x in unique(initial)
            (x == 0 || count(==(x),initial) < 2) && continue
            x == n && break
            best = replace(best,x=>0)
            probe(best,true)
        end
        probe([0],true)
    elseif n > 0
        probe([0])
    end
    for _ in 1:(n > 10 ? 2 : 1)
        # Size probes can extend the suffix. Neighbor probes cannot.
        for k in unique([1,hi])
            1 <= k <= hi || continue
            child = spawn!(rng)
            probe([k; [integer!(child,0,bound(k)) for _ in 1:min(k,16)]])
        end
        for _ in 1:6, k in 2:min(5,hi-1)
            k != n && probe([k])
        end
    end
    push!(trace,event!(Case(nothing,Any[0]),p,"final"))
    Object("status"=>"fail","draws"=>[0],"blob"=>blob([0]))
end
