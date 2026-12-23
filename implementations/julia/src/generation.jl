struct Interrupted <: Exception end
const Span = Tuple{Int,Int}

struct Case
    rng::Union{Stream,Nothing}
    prefix::Vector{Any}
    nodes::Vector{Object}
    groups::Vector{Vector{Span}}
    labels::Dict{Any,Int}
    depth::Int
    spans::Vector{Any}
    strict::Bool
end
Case(r, prefix=Any[];depth=0,strict=false) =
    Case(r,prefix,Object[],Vector{Span}[],Dict{Any,Int}(),depth,Any[],strict)

include("clones.jl")

function span(f,tc,label)
    k = get!(tc.labels,label) do
        push!(tc.groups,Span[])
        length(tc.groups)
    end
    group = tc.groups[k]
    i = length(group)+1
    start = length(tc.nodes)+1
    push!(group,(start,0))
    try
        f()
    finally
        group[i] = (start,length(tc.nodes)+1)
    end
end

intnode(lo,hi,x) = Object("type"=>"integer","value"=>x,"was_forced"=>false,
    "constraints"=>Object("min_value"=>lo,"max_value"=>hi,"shrink_towards"=>0,"weights"=>nothing))
boolnode(q,x,forced) = Object("type"=>"boolean","value"=>x,"was_forced"=>forced,
    "constraints"=>Object("p"=>q))

# A field consumes exactly one choice, without a separate mutation span.
function integerfield!(tc,lo,hi,dependent=false,samplefield=integer!)
    i = length(tc.nodes)+1
    recordprimitive!(tc,"integer")
    if i <= length(tc.prefix)
        x = tc.prefix[i]
        if !(x isa Union{Int,Int128,BigInt} && lo <= x <= hi)
            tc.strict && throw(Interrupted())
            x = clamp(0,lo,hi)
            if !dependent && lo != hi
                x += x < hi ? 1 : -1
            end
        end
    else
        x = samplefield(tc.rng,lo,hi)
    end
    push!(tc.nodes,intnode(lo,hi,x))
    x
end

int!(tc,lo,hi,dependent=false) = span(()->integerfield!(tc,lo,hi,dependent),tc,"int")

function flag!(tc,q,forced=nothing,collection=false)
    i = length(tc.nodes)+1
    recordprimitive!(tc,"boolean")
    tc.strict && !(tc.prefix[i] isa Bool) && throw(Interrupted())
    x = if forced !== nothing
        forced
    elseif i <= length(tc.prefix)
        tc.prefix[i] !== false
    elseif tc.rng === nothing
        false
    elseif collection
        coin!(tc.rng,q)
    else
        word!(tc.rng) < trunc(UInt64,q*2.0^64)
    end
    push!(tc.nodes,boolnode(q,x,forced !== nothing))
    x
end

probability(a,b) = a == b ? 0.99 : 1-1/(2+min(max(a,5),(b-a)/2))
function more!(tc,p,n,stop=false)
    a,b = p["minimum"],p["maximum"]
    a == b && return n < a
    forced = stop || n >= b ? false : n < a ? true : nothing
    forced !== nothing && force_slot!(tc, forced)
    flag!(tc,probability(a,b),forced,true)
end

function label(p)
    kind = p["kind"]
    kind == "weighted" && return "boolean"
    kind in ("branch","tuple") && return (kind,Tuple(label.(p["parts"])))
    kind == "sequence" && return (kind,label(p["element"]))
    kind
end
integerdraw!(tc,lo,hi,dep=false) = span(()->int!(tc,lo,hi,dep),tc,"integer")
draw!(tc,p) = span(()->generatevalue!(tc,p),tc,label(p))

function generatevalue!(tc,p)
    kind = p["kind"]
    ints() = integerdraw!(tc,p["lo"],p["hi"])
    boolean() = draw!(tc,Object("kind"=>"boolean"))
    kind == "ipv4" && return ipv4!(tc,p)
    if kind == "uuid"
        p["allow_nil"] && flag!(tc,0.1) && return repeat("0",32)
        x = (host!(tc,64) << 64) | host!(tc,64)
        v = p["version"]
        x = iszero(v) ? max(x,one(UInt128)) :
            (x & 0xffffffffffff0fff3fffffffffffffff) | (UInt128(v) << 76) | (UInt128(1) << 63)
        return string(x,base=16,pad=32)
    end
    kind == "ipv6" && return ipv6!(tc,p)
    kind == "tree" && return tree!(tc,p)
    kind == "float" && return ["f64",string(bits(floatdraw!(tc,p)),base=16,pad=16)]
    kind in ("text","binary","characters") && return sized!(tc,p)
    if kind == "integer"
        return int!(tc,p["lo"],p["hi"])
    elseif kind == "constant"
        return p["value"]
    elseif kind in ("boolean","weighted")
        q = Float64(get(p,"p",0.5))
        return span(()->flag!(tc,q,q in (0,1) ? Bool(q) : nothing),tc,"bool")
    elseif kind == "affine"
        return p["offset"] + p["scale"]*ints()
    elseif kind in ("sample","branch")
        xs = kind == "sample" ? p["values"] : p["parts"]
        x = xs[1+int!(tc,0,length(xs)-1)]
        return kind == "sample" ? x : draw!(tc,x)
    elseif kind == "tuple"
        return Any[draw!(tc,x) for x in p["parts"]]
    elseif kind in ("list","sequence","set","unique")
        xs,rejected = Any[],0
        while true
            stop = rejected > max(3,2*length(xs))
            stop && length(xs) < p["minimum"] && throw(Interrupted())
            more!(tc,p,length(xs),stop) || break
            x = kind == "sequence" ? draw!(tc,p["element"]) : ints()
            if kind in ("set","unique") && x in xs
                rejected += 1
            else
                push!(xs,x)
            end
        end
        return kind == "set" ? Any["set",sort(xs)] : xs
    elseif kind == "filter"
        for _ in 1:3
            x = span(ints,tc,"attempt")
            x % p["divisor"] != 0 && return x
        end
        throw(Interrupted())
    elseif kind == "flatmap"
        n = ints()
        return Any[n,[boolean() for _ in 1:n]]
    elseif kind in ("permutation","subsequence","dict")
        xs = p["values"]
        left,picked,dict = collect(eachindex(xs)),Int[],Object()
        while !isempty(left) && (kind == "permutation" || more!(tc,p,length(picked)))
            i = popat!(left,1+int!(tc,0,length(left)-1))
            push!(picked,i)
            kind == "dict" && (dict[xs[i]] = boolean())
        end
        kind == "dict" && return dict
        kind == "subsequence" && sort!(picked)
        return xs[picked]
    end
    throw(ArgumentError("unknown generator $kind"))
end

function verdict(p,draws)
    x = p["kind"] == "streams" ? sum(big,draws;init=big(0)) : p["kind"] == "list" ? sum(draws[1],init=0) : first(draws)
    if p["kind"] == "counted-sum"
        x = sum(big, Iterators.drop(draws, 1); init=big(0))
    end
    get(p,"even_only",false) && isodd(x) && return "reject"
    haskey(p,"multiple_of") && x % p["multiple_of"] != 0 && return "reject"
    haskey(p,"fail_at") && p["fail_at"] <= x <= get(p,"fail_through",x) && return "fail"
    "pass"
end

function event!(tc,p,phase="generate")
    local draws,status
    try
        if p["kind"] == "streams"
            draws = Any[]
            streamdraws!(tc,p,draws)
        elseif p["kind"] in ("counted", "counted-sum")
            lo,hi = p["lo"],p["hi"]
            n = integerdraw!(tc,lo,hi)
            limit = get(p,"sized",false) ? hi ÷ max(n,1) : hi
            draws = Any[n]
            for _ in 1:n
                push!(draws,integerdraw!(tc,lo,limit))
            end
        elseif p["kind"] == "dependent"
            a,b = ntuple(_->integerdraw!(tc,p["lo"],p["hi"]),2)
            draws = Any[a,b,integerdraw!(tc,min(a,b),max(a,b),true)]
        else
            draws = Any[draw!(tc,p)]
        end
        status = verdict(p,draws)
    catch err
        err isa Interrupted || rethrow()
        p["kind"] == "streams" || (draws = Any[])
        status = "interrupted"
    end
    Object("draws"=>draws,"phase"=>phase,"verdict"=>status,"choice_nodes"=>tc.nodes)
end

function nodevalues(nodes)
    Any[n["type"] == "clone" ? CloneRecord(nodevalues(n["value"])) : n["value"] for n in nodes]
end
tape(tc) = nodevalues(tc.nodes)
key(xs) = [(typeof(x),x isa CloneRecord ? key(x.children) : x) for x in xs]

function mutate!(emit,tc,r,seen)
    groups = filter(xs->length(xs)>1,[sort!(unique(g)) for g in tc.groups])
    isempty(groups) && return
    vs = tape(tc)
    for _ in 1:5
        group = pick!(r,groups)
        i = index!(r,length(group))
        j = index!(r,length(group)-1)
        j += j >= i
        (a,b),(c,d) = group[min(i,j)],group[max(i,j)]
        (a == b || c == d || tc.nodes[a]["constraints"] != tc.nodes[c]["constraints"]) && continue
        prefix = if d <= b
            vcat(vs[1:c-1],vs[a:end])
        else
            src = isone(word!(r)>>63) ? vs[a:b-1] : vs[c:d-1]
            vcat(vs[1:a-1],src,vs[b:c-1],src,vs[d:end])
        end
        if key(prefix) ∉ seen
            emit(Case(spawn!(r),prefix)) && return
        end
    end
end

replaycase(encoded) = Case(nothing,choices(encoded);strict=true)

function finishreplay(tc)
    used = tape(tc)
    validprefix(used,tc.prefix) ||
        throw(ArgumentError("invalid choice shape or value"))
    blob(used)
end

function replay(p,encoded)
    tc = replaycase(encoded)
    event = event!(tc,p,"final")
    event["verdict"] == "interrupted" && throw(ArgumentError("invalid replay"))
    finishreplay(tc)
    event
end

function runprogram(p,seed,budget)
    if p["kind"] == "counted-sum" && (!haskey(p,"fail_at") || !(get(p,"shrink",nothing) === false || (get(p,"shrink",nothing) === true && (p["fail_at"] == 0 || (p["fail_at"] == 1 && p["hi"] <= 10)))))
        throw(ArgumentError("counted-sum requires a threshold and can shrink to zero or one"))
    end
    budget > 0 || throw(ArgumentError("invalid budget"))
    r = Stream(seed)
    seen,trace = Set{Any}(),Object[]
    valid,invalid = 0,0
    done = false
    outcome = Object("status"=>"pass")
    function emit(tc)
        e = event!(tc,p)
        push!(trace,e)
        push!(seen,key(tape(tc)))
        if e["verdict"] == "pass"
            valid += 1
        elseif e["verdict"] == "fail"
            outcome = Object("status"=>"fail","draws"=>e["draws"])
            done = true
        else
            invalid += 1
            if valid < 10 && invalid >= 50 && !get(p,"suppress_filter",false)
                outcome = Object("status"=>"health_check","check"=>"filter_too_much")
                done = true
            elseif invalid > 458+100*valid
                valid == 0 && (outcome = Object("status"=>"unsatisfiable"))
                done = true
            end
        end
        done |= valid >= budget || isempty(tc.nodes)
    end
    budget > 1 && emit(Case(nothing))
    while !done
        tc = Case(spawn!(r))
        emit(tc)
        if !done && valid >= 10 && last(trace)["verdict"] == "pass"
            mutate!(emit,tc,r,seen)
        end
    end
    if outcome["status"] == "fail"
        outcome = (p["kind"] == "streams" || (p["kind"] == "counted-sum" && !p["shrink"])) ? finishstreams!(p,trace,r) :
                  p["kind"] in ("counted","counted-sum") ? shrink_counted!(p,trace,r) : shrink!(p,trace,r)
    end
    Object("trace"=>trace,"result"=>outcome)
end
