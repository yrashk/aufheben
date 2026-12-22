export tuples, integers, booleans, sample, check, PropertyFailure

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

"""Check draws until a false result. Pass reproduce=err.blob to replay a PropertyFailure."""
function check(property,g::Generator; seed::Integer=0,cases::Int=100,reproduce=nothing)
    if reproduce !== nothing
        failure,_ = replayfailure(property,g,reproduce,seed)
        throw(failure)
    end
    cases >= 1 || throw(ArgumentError("invalid case count"))
    r = Stream(seed)
    for i in 1:cases
        tc = Case(i == 1 && cases > 1 ? nothing : spawn!(r))
        x = g.draw(tc)
        property(x) || throw(PropertyFailure(seed,i,x,blob(tape(tc))))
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
