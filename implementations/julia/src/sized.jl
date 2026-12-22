# Hegel GLOBAL_CONSTANTS_STRINGS, see LICENSE.hegel.
const strings = JSON.parse(read(joinpath(@__DIR__,"strings.json"),String))
Base.include_dependency(joinpath(@__DIR__,"strings.json"))

function scalar_intervals(p)
    pieces = Vector{Int}[]
    if haskey(p,"alphabet")
        for c in p["alphabet"]
            push!(pieces,[Int(c),Int(c)])
        end
    else
        limit = Dict("ascii"=>127,"latin-1"=>255,"utf-8"=>1114111)[get(p,"codec","utf-8")]
        lo = get(p,"min_codepoint",0)
        hi = min(limit,get(p,"max_codepoint",limit))
        excluded = sort!(unique(Int.(collect(get(p,"exclude_characters","")))))
        for (a,b) in ((lo,min(hi,55295)),(max(lo,57344),hi))
            for x in excluded
                a <= x <= b || continue
                a < x && push!(pieces,[a,x-1])
                a = x+1
            end
            a <= b && push!(pieces,[a,b])
        end
        for x in Int.(collect(get(p,"include_characters","")))
            (x > limit || x in excluded) && throw(ArgumentError("invalid included character"))
            push!(pieces,[x,x])
        end
    end
    intervals = Vector{Int}[]
    for pair in sort!(pieces,by=first)
        if !isempty(intervals) && pair[1] <= last(intervals)[2]+1
            last(intervals)[2] = max(last(intervals)[2],pair[2])
        else
            push!(intervals,pair)
        end
    end
    intervals
end

function sized!(tc,p)
    a,b = p["kind"] == "characters" ? (1,1) : (p["minimum"],p["maximum"])
    r = tc.rng
    constraints = Object("min_size"=>a,"max_size"=>b)
    function size!()
        a == b && return a
        u = unit!(r)
        iszero(u) ? b : min(b,a+trunc(Int,log(u)/log(probability(a,b))))
    end
    binary = p["kind"] == "binary"
    pool = String[]
    intervals = binary ? Vector{Int}[] : scalar_intervals(p)
    below(x) = sum((clamp(x-l,0,h-l+1) for (l,h) in intervals); init=0)
    count = below(1114112)
    start,stop = below(48), min(count,below(90)+1)
    function scalar(i)
        j = i < stop-start ? i+start : i < stop ? stop-1-i : i
        for (l,h) in intervals
            j <= h-l && return Char(l+j)
            j -= h-l+1
        end
        throw(BoundsError(intervals,i))
    end
    if binary
        push!(pool,repeat("\0",a))
        a == 0 < b && push!(pool,"\0")
        a <= 1 <= b && push!(pool,"\xff")
    else
        if isempty(intervals)
            a == 0 || throw(ArgumentError("empty alphabet"))
            return ""
        end
        constraints["intervals"] = intervals
        allowed(c) = any(pair->pair[1] <= Int(c) <= pair[2],intervals)
        push!(pool,repeat(string(scalar(0)),a))
        a == 0 < b && push!(pool,"")
        for n in 1:2
            a <= n <= b && push!(pool,repeat(string(scalar(0)),n))
        end
        for s in strings
            if a <= length(s) <= b && all(allowed,s)
                push!(pool,s)
            end
        end
    end

    raw = if length(tc.nodes) < length(tc.prefix)
        x = tc.prefix[length(tc.nodes)+1]
        if binary && x isa AbstractVector && first(x) == "bytes"
            data = base64decode(last(x))
            a <= length(data) <= b ? String(data) : first(pool)
        elseif !binary && x isa String && a <= length(x) <= b && all(allowed,x)
            x
        else
            first(pool)
        end
    elseif r === nothing
        first(pool)
    elseif unit!(r) < min(0.5,0.01*length(pool))
        pick!(r,pool)
    elseif binary
        String(UInt8[(word!(r) >> 32) & 255 for _ in 1:size!()])
    else
        n = count
        position() = n <= 256 ? index!(r,n)-1 : unit!(r)<0.2 ? 255+index!(r,n-256) : index!(r,256)-1
        subset = [scalar(position()) for _ in 1:index!(r,min(10,n))]
        String(Char[pick!(r,subset) for _ in 1:size!()])
    end
    value = binary ? ["bytes",base64encode(raw)] : raw
    push!(tc.nodes,Object("type"=>(binary ? "bytes" : "string"),"value"=>value,
                          "was_forced"=>false,"constraints"=>constraints))
    value
end
