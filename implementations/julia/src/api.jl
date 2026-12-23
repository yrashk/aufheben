export chain, tuples, integers, booleans, sample, check, PropertyFailure

struct Generator{F}
    draw::F
end

function integers(lo::Integer=typemin(Int),hi::Integer=typemax(Int))
    lo <= hi || throw(ArgumentError("empty integer range"))
    Generator(tc->integerdraw!(tc,lo,hi))
end

tuples(gs::Generator...) = Generator(tc->map(g->g.draw(tc),gs))

function booleans(q::Real=0.5)
    0 <= q <= 1 || throw(ArgumentError("invalid probability"))
    Generator(tc->flag!(tc,Float64(q),q in (0,1) ? Bool(q) : nothing))
end

"""Use the first draw to construct the generator for the next draw."""
chain(f, g::Generator) = Generator(tc -> f(g.draw(tc)).draw(tc))

Base.map(f,g::Generator) = Generator(tc->f(g.draw(tc)))
sample(g::Generator; seed::Integer=0) = g.draw(Case(spawn!(Stream(seed))))

struct PropertyFailure <: Exception
    seed::UInt64
    index::Int
    value
    blob::String
end
function Base.showerror(io::IO,e::PropertyFailure)
    print(io,"Failed at seed ",e.seed,", case ",e.index,", value ",repr(e.value))
end

function replayfailure(property,g::Generator,encoded,seed)
    tc = replaycase(encoded)
    x = try
        g.draw(tc)
    catch err
        err isa Interrupted || rethrow()
        throw(ArgumentError("invalid replay"))
    end
    consumed = finishreplay(tc)
    property(x) && throw(ArgumentError("failure did not reproduce"))
    PropertyFailure(seed,1,x,consumed),tc.nodes
end

# For dependent generators, removing a count can remove later draws.
# Replay the generator to discover the actual new shape before testing.
function reduce_compound(property, g, tc, r, seed, i)
    best = tc
    function propose(index, candidate)
        xs = tape(best)
        xs[index] = candidate
        trial = Case(nothing, xs; strict=true)
        value = try
            g.draw(trial)
        catch err
            err isa Interrupted || rethrow()
            return false
        end
        validprefix(tape(trial), xs) || return false
        property(value) && return false
        best = trial
        true
    end
    # A shorter shape can need a different suffix to keep failing.
    # Try small selectors once, before coordinate minimization. Only
    # restart the suffix if the strict attempt actually dropped choices.
    for index in eachindex(tc.nodes)
        index <= length(best.nodes) || break
        node = best.nodes[index]
        node["type"] == "integer" && !node["was_forced"] || continue
        node["constraints"]["min_value"] == 0 && 0 < node["value"] <= 10 || continue
        for candidate in 0:Int(node["value"])-1
            xs = tape(best)
            xs[index] = candidate
            trial = Case(nothing, xs; strict=true)
            value = try
                g.draw(trial)
            catch err
                err isa Interrupted || rethrow()
                break
            end
            length(trial.nodes) < length(xs) || break
            validprefix(tape(trial), xs) || break
            if !property(value)
                best = trial
                break
            end
            length(trial.nodes) == index && continue
            prefix = xs[1:index]
            improved = false
            for _ in 1:3
                fresh = Case(spawn!(r), prefix)
                value = g.draw(fresh)
                length(fresh.nodes) < length(xs) || continue
                validprefix(prefix, tape(fresh)) || continue
                if !property(value)
                    best = fresh
                    improved = true
                    break
                end
            end
            improved && break
        end
    end
    function simplify(index)
        node = best.nodes[index]
        node["was_forced"] && return
        x = node["value"]
        if node["type"] == "boolean"
            x && propose(index, false)
        elseif node["type"] == "integer"
            bounds = node["constraints"]
            center = clamp(big(0), big(bounds["min_value"]), big(bounds["max_value"]))
            x == center && return
            propose(index, canonical(center)) && return
            # Work in unbounded distances, even for typemin(Int).
            distance = big(x) - center
            a, b = big(0), abs(distance)
            while b - a > 1
                mid = (a + b) ÷ 2
                if propose(index, canonical(center + sign(distance) * mid))
                    b = mid
                else
                    a = mid
                end
            end
        end
    end
    for _ in 1:500
        before = best
        j = 1
        while j <= length(best.nodes)
            simplify(j)
            j += 1
        end
        before === best && break
    end
    failure, _ = replayfailure(property, g, blob(tape(best)), seed)
    PropertyFailure(seed, i, failure.value, failure.blob)
end

function reduce_failure(property, g, tc, r, seed, i)
    all(n -> n["type"] in ("integer", "boolean"), tc.nodes) ||
        throw(ArgumentError("callback reduction requires integer or Boolean choices"))
    if length(tc.nodes) != 1 || only(tc.nodes)["type"] != "integer"
        return reduce_compound(property, g, tc, r, seed, i)
    end
    c = only(tc.nodes)["constraints"]
    lo, hi = c["min_value"], c["max_value"]
    big(hi) - lo <= typemax(Int) || return reduce_compound(property, g, tc, r, seed, i)
    p = Object("kind"=>"integer", "lo"=>lo, "hi"=>hi)
    trace = Object[Object("choice_nodes"=>tc.nodes)]
    # Rebuild the public value on every trial, including mapped generators.
    value = nothing
    function judge(raw)
        trial = Case(nothing, Any[raw]; strict=true)
        value = g.draw(trial)
        length(trial.nodes) == 1 || throw(ArgumentError("generator changed shape"))
        property(value) ? "pass" : "fail"
    end
    result = shrink!(p, trace, r; judge)
    PropertyFailure(seed, i, value, result["blob"])
end

"""Check draws until a false result. For integer and Boolean draws,
`shrink=true` reruns the callback on simpler inputs. Keep the predicate
deterministic. Pass `reproduce=err.blob` to replay the saved choice once."""

function check(property,g::Generator; seed::Integer=0,cases::Int=100,reproduce=nothing,shrink::Bool=false)
    if reproduce !== nothing
        failure,_ = replayfailure(property,g,reproduce,seed)
        throw(failure)
    end
    cases >= 1 || throw(ArgumentError("invalid case count"))
    r = Stream(seed)
    for i in 1:cases
        tc = Case(i == 1 && cases > 1 ? nothing : spawn!(r))
        x = g.draw(tc)
        if !property(x)
            shrink && throw(reduce_failure(property, g, tc, r, seed, i))
            throw(PropertyFailure(seed,i,x,blob(tape(tc))))
        end
    end
    nothing
end

export text, binary
function sizedgenerator(kind,a,b)
    0 <= a <= b || throw(ArgumentError("invalid size range"))
    p = Object("kind"=>kind,"minimum"=>a,"maximum"=>b)
    Generator(tc->draw!(tc,p))
end
text(a::Int=0,b::Int=64) = sizedgenerator("text",a,b)
binary(a::Int=0,b::Int=64) = map(x->base64decode(x[2]),sizedgenerator("binary",a,b))

export floats
function floats(lo::Real=-Inf,hi::Real=Inf; width::Int=64)
    width in (32,64) && lo <= hi && lo < Inf && hi > -Inf || throw(ArgumentError("invalid float range"))
    p = Object("kind"=>"float","lo"=>Float64(lo),"hi"=>Float64(hi),"width"=>width)
    Generator(tc->floatdraw!(tc,p))
end

export characters
"""Generate one scalar as a string, adding explicit inclusions outside the bounds."""
function characters(;codec="utf-8", min_codepoint=0, max_codepoint=1114111,
                    include_characters="", exclude_characters="")
    0 <= min_codepoint <= max_codepoint <= 1114111 || throw(ArgumentError("invalid scalar bounds"))
    codec in ("ascii","latin-1","utf-8") || throw(ArgumentError("unknown codec"))
    p = Object("kind"=>"characters","codec"=>codec,"min_codepoint"=>min_codepoint,
               "max_codepoint"=>max_codepoint,"include_characters"=>include_characters,
               "exclude_characters"=>exclude_characters)
    isempty(scalar_intervals(p)) && throw(ArgumentError("empty alphabet"))
    Generator(tc->draw!(tc,p))
end

export cloned
"""Run a generator in a fresh child stream, retaining its nested replay tape."""
cloned(g::Generator) = Generator(tc->g.draw(clone!(tc)))

export ipv4, ipv6, uuids

"""Generate a dotted IPv4 address, optionally within a canonical network."""
ipv4() = Generator(tc->draw!(tc,Object("kind"=>"ipv4")))
function ipv4(base::Integer,prefix::Integer)
    0 <= prefix <= 32 && 0 <= base <= typemax(UInt32) &&
        iszero(Int(base) & ((1 << (32-Int(prefix)))-1)) || throw(ArgumentError("invalid IPv4 network"))
    p = Object("kind"=>"ipv4","base"=>Int(base),"prefix"=>Int(prefix))
    Generator(tc->draw!(tc,p))
end

"""Generate a 32-digit hexadecimal address, optionally mixed with dotted IPv4."""
function ipv6(; mixed::Bool=false)
    p = Object("kind"=>"ipv6","mixed"=>mixed)
    Generator(tc->draw!(tc,p))
end

"""Generate UUID hex digits. Only unversioned draws can opt into the nil branch."""
function uuids(; version::Integer=0, allow_nil::Bool=false)
    0 <= version <= 5 && (!allow_nil || iszero(version)) || throw(ArgumentError("invalid UUID options"))
    p = Object("kind"=>"uuid","version"=>Int(version),"allow_nil"=>allow_nil)
    Generator(tc->draw!(tc,p))
end
