# Hegel GLOBAL_CONSTANTS_STRINGS, see LICENSE.hegel.
const strings = JSON.parse(read(joinpath(@__DIR__,"strings.json"),String))
Base.include_dependency(joinpath(@__DIR__,"strings.json"))

function sized!(tc,p)
    a,b = p["minimum"],p["maximum"]
    r = tc.rng
    constraints = Object("min_size"=>a,"max_size"=>b)
    function size!()
        a == b && return a
        u = unit!(r)
        iszero(u) ? b : min(b,a+trunc(Int,log(u)/log(probability(a,b))))
    end
    binary = p["kind"] == "binary"
    pool = String[]
    order = Char[]
    function scalar(i)
        isempty(order) || return order[i+1]
        Char(i < 43 ? 48+i : i < 91 ? 90-i : i < 0xd800 ? i : i+0x800)
    end
    if binary
        push!(pool,repeat("\0",a))
        a == 0 < b && push!(pool,"\0")
        a <= 1 <= b && push!(pool,"\xff")
    else
        chars = Char[]
        if !haskey(p,"alphabet")
            constraints["intervals"] = [[0,55295],[57344,1114111]]
        else
            chars = sort!(unique(collect(p["alphabet"])))
            if isempty(chars)
                a == 0 || throw(ArgumentError("empty alphabet"))
                return ""
            end
            intervals = Vector{Int}[]
            for c in chars
                if !isempty(intervals) && last(intervals)[2] == Int(c)-1
                    last(intervals)[2] = Int(c)
                else
                    push!(intervals,[Int(c),Int(c)])
                end
            end
            constraints["intervals"] = intervals
            start = searchsortedfirst(chars,'0')
            stop = min(length(chars),searchsortedfirst(chars,'Z'))
            order = vcat(chars[start:stop],reverse(chars[1:start-1]),chars[stop+1:end])
        end
        push!(pool,repeat(string(scalar(0)),a))
        a == 0 < b && push!(pool,"")
        for n in 1:2
            a <= n <= b && push!(pool,repeat(string(scalar(0)),n))
        end
        for s in strings
            if a <= length(s) <= b && (isempty(chars) || all(c->c in chars,s))
                push!(pool,s)
            end
        end
    end

    raw = if r === nothing
        first(pool)
    elseif unit!(r) < min(0.5,0.01*length(pool))
        pick!(r,pool)
    elseif binary
        String(UInt8[(word!(r) >> 32) & 255 for _ in 1:size!()])
    else
        n = isempty(order) ? 1112064 : length(order)
        position() = n <= 256 ? index!(r,n)-1 : unit!(r)<0.2 ? 255+index!(r,n-256) : index!(r,256)-1
        subset = [scalar(position()) for _ in 1:index!(r,min(10,n))]
        String(Char[pick!(r,subset) for _ in 1:size!()])
    end
    value = binary ? ["bytes",base64encode(raw)] : raw
    push!(tc.nodes,Object("type"=>(binary ? "bytes" : "string"),"value"=>value,
                          "was_forced"=>false,"constraints"=>constraints))
    value
end
