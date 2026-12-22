export integers, booleans, sample, check, PropertyFailure

struct Generator{F}
    draw::F
end

function integers(lo::Int=typemin(Int),hi::Int=typemax(Int))
    lo <= hi || throw(ArgumentError("empty integer range"))
    Generator(tc->integerdraw!(tc,lo,hi))
end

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
end
function Base.showerror(io::IO,e::PropertyFailure)
    print(io,"Failed at seed ",e.seed,", case ",e.index,", value ",repr(e.value))
end

"""Check independent draws and throw PropertyFailure on the first false result."""
function check(property,g::Generator; seed::Integer=0,cases::Int=100)
    cases >= 1 || throw(ArgumentError("invalid case count"))
    r = Stream(seed)
    for i in 1:cases
        tc = Case(i == 1 && cases > 1 ? nothing : spawn!(r))
        x = g.draw(tc)
        property(x) || throw(PropertyFailure(seed,i,x))
    end
    nothing
end
