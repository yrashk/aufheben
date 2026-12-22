# SplitMix64 and xoshiro256++, followed by Hegel's per-case distributions.
# See LICENSE.hegel for upstream attribution.
mutable struct Stream
    state::NTuple{4, UInt64}
    ints::Vector{Float64}
    floats::Vector{Float64}
end

function Stream(seed::Integer)
    state = ntuple(4) do i
        z = UInt64(seed) + UInt64(i) * 0x9e3779b97f4a7c15
        z = (z ⊻ (z >> 30)) * 0xbf58476d1ce4e5b9
        z = (z ⊻ (z >> 27)) * 0x94d049bb133111eb
        z ⊻ (z >> 31)
    end
    Stream(state, Float64[], Float64[])
end

function word!(r::Stream)
    a,b,c,d = r.state
    out = a + bitrotate(a+d,23)
    t = b << 17
    c ⊻= a
    d ⊻= b
    r.state = (a ⊻ d, b ⊻ c, c ⊻ t, bitrotate(d,45))
    out
end

unit!(r) = (word!(r) >> 11) / 9007199254740992.0
coin!(r,q) = (word!(r) & 255) >= clamp(trunc(Int,256*(1-q)),1,255)
function index!(r,n)
    product() = (word!(r) >> 32)*UInt64(n)
    high,low = divrem(product(),UInt64(1)<<32)
    if low > (UInt64(1)<<32)-n
        high += (low+(product() >> 32)) >> 32
    end
    1+Int(high)
end
pick!(r,xs) = xs[index!(r,length(xs))]

function uniform!(r,lo,hi)
    n = UInt128(Int128(hi)-lo+1)
    # Split the product explicitly since Julia has no primitive UInt256.
    function limbs()
        a,b = UInt128(word!(r)),UInt128(word!(r))
        left = a*n
        right = b*n + (left >> 64)
        right >> 64, (right << 64) | (left & typemax(UInt64))
    end
    high,low = limbs()
    if low > -n
        high += low + first(limbs()) < low
    end
    typeof(lo)(Int128(lo)+Int128(high))
end

function gamma!(r,a)
    a < 1 && return gamma!(r,a+1)*unit!(r)^(1/a)
    d = a-1/3
    c = 1/sqrt(9*d)
    while true
        x = sqrt(-2*log(1-unit!(r)))*cos(2*pi*unit!(r))
        t = 1+c*x
        t <= 0 && continue
        v = t*t*t
        u = unit!(r)
        if u < 1-0.0331*x*x*x*x || log(u) < 0.5*x*x + d*(1-v+log(v))
            return d*v
        end
    end
end

function spawn!(parent::Stream)
    r = Stream(ntuple(_ -> word!(parent),4), Float64[], Float64[])
    function weights(params)
        xs = [gamma!(r,a) for a in params]
        xs ./ foldl(+,xs)
    end
    r.ints = weights((0.08,0.8,0.12,2.2))
    r.floats = weights(vcat(fill(0.25,9),fill(0.125,5),[0.25,0.25,4.0]))
    r
end

const special = let pool = collect(-8:8)
    for k in 4:13
        n = 1 << k
        append!(pool,[-n,1-n,n-1,n])
    end
    for k in (15,31,63)
        append!(pool,[-(1 << k),(1 << k)-1])
    end
    sort!(pool)
end

const diffuse = let pool = Int[]
    bases = vcat([510510,6469693230,304250263527210], 2 .^ (16:62),
                 factorial.(9:20), 10 .^ (5:18))
    for b in bases, d in -1:1, s in (-1,1)
        push!(pool,s*(b+d))
    end
    append!(pool,[typemin(Int),typemin(Int)+1,typemax(Int)])
    sort!(unique!(pool))
end

function outer(x)
    z = log2(1+abs(x))/13
    0.5 + copysign(0.5,x)*(z/sqrt(2+z*z))
end
const left,right = outer(-256.0),outer(256.0)
const density = 0.35355339059327423 * (1+(log2(257.0)/13)^2/2)^(-1.5) / (13*257*log(2.0))
const alpha = 1/(512*density+(1-(right-left)))
const beta = alpha*density*512
const edge = alpha*left

function cdf(x)
    x < -256 && return alpha*outer(x)
    x <= 256 && return edge + beta*((x+256)/512)
    edge + beta + alpha*(outer(x)-right)
end

function inverse(u)
    edge < u < edge+beta && return -256+512*((u-edge)/beta)
    p = u <= edge ? u/alpha : right+(u-edge-beta)/alpha
    y = 13*((2*p-1)/sqrt(2*p*(1-p)))
    copysign(tail_expm1(abs(y)*log(2.0)),y)
end

const unsigned_diffuse = sort!(unique!(vcat(Int128.(diffuse),
    [base+d for base in (Int128(1)<<63,Int128(10)^19,Int128(1)<<64,Int128(32589158477190044730),Int128(1)<<65) for d in -1:1])))

function integer!(r,lo::Integer,hi::Integer)
    lo <= hi || throw(ArgumentError("empty range"))
    if lo < typemin(Int) || hi > typemax(UInt64) || lo < 0 && hi > typemax(Int)
        return canonical(biginteger!(r,BigInt(lo),BigInt(hi)))
    elseif hi > typemax(Int)
        x = sampleinteger!(r, Int128(lo), Int128(hi), unsigned_diffuse)
        return x <= typemax(Int) ? Int(x) : x
    end
    sampleinteger!(r,Int(lo),Int(hi),diffuse)
end

function sampleinteger!(r,lo::T,hi::T,constants) where {T<:Signed}
    lo > hi && throw(ArgumentError("empty range"))
    (r === nothing || lo == hi) && return clamp(0,lo,hi)
    u = unit!(r)
    within(xs) = @view xs[searchsortedfirst(xs,lo):searchsortedlast(xs,hi)]
    if Int128(hi)-lo < 256
        pool = sort!(unique!(vcat([lo,hi],within(special),within(constants))))
        u < min(0.5,0.01*length(pool)) && return pick!(r,pool)
    else
        cutoff = r.ints[1]
        u < cutoff && return pick!(r,(lo,hi,lo+1,hi-1))
        for (i,xs) in enumerate((special,constants))
            cutoff += r.ints[i+1]
            if u < cutoff && !isempty(within(xs))
                return pick!(r,within(xs))
            end
        end
    end
    a,b = cdf(lo-0.5),cdf(hi+0.5)
    b-a < 1e-13 && return uniform!(r,lo,hi)
    x = inverse(a+unit!(r)*(b-a))
    x >= Float64(typemax(T)) && return hi
    x <= Float64(typemin(T)) && return lo
    clamp(round(T,x,RoundNearestTiesAway),lo,hi)
end

# SunPro reduction for the positive inverse-CDF tail. See LICENSE.expm1.
function tail_expm1(v)
    k = round(Int,v*1.4426950408889634)
    hi = v-k*0.6931471803691238
    lo = k*1.9082149292705877e-10
    x = hi-lo
    c = hi-x-lo
    h = 0.5*x*x
    poly = 0.0
    for a in (-2.0109921818362437e-7,4.008217827329362e-6,-7.936507578674879e-5,
              0.0015873015872548146,-0.03333333333333313,1.0)
        poly = a+h*poly
    end
    t = 3.0-poly*0.5*x
    e = x*(h*((poly-t)/(6.0-x*t))-c)-c-h
    scale = 2.0^k
    k > 56 && return (x-e+1.0)*scale-1.0
    k < 20 && return (x-e+(1.0-1.0/scale))*scale
    (x-(e+1.0/scale)+1.0)*scale
end

const signed_diffuse = sort!(unique!(vcat(unsigned_diffuse, -unsigned_diffuse)))

# Arbitrary precision intervals switch distributions at the i128 boundary.
function biginteger!(r,lo,hi)
    (r === nothing || lo == hi) && return clamp(0,lo,hi)
    wide = lo < typemin(Int128) || hi > typemax(Int128)
    width = hi-lo
    within(xs) = @view xs[searchsortedfirst(xs,lo):searchsortedlast(xs,hi)]
    u = unit!(r)
    if !wide && width < 256
        pool = sort!(unique!(vcat([lo,hi],within(special),within(signed_diffuse))))
        u < min(0.5,0.01*length(pool)) && return pick!(r,pool)
    else
        cutoff = r.ints[1]
        u < cutoff && return pick!(r,unique([lo,hi,lo+1,hi-1]))
        cutoff += r.ints[2]
        u < cutoff && !isempty(within(special)) && return pick!(r,within(special))
        if u < cutoff + r.ints[3]
            pool = if wide
                n = min(128,ndigits(width,base=2))
                powers = [big(1) << i for i in 1:n]
                vcat(-reverse(powers),powers)
            else
                signed_diffuse
            end
            !isempty(within(pool)) && return pick!(r,within(pool))
        end
        wide && return magnitude!(r,lo,hi)
    end
    a,b = cdf(Float64(lo)-0.5),cdf(Float64(hi)+0.5)
    if b-a >= 1e-13
        return clamp(round(BigInt,inverse(a+unit!(r)*(b-a)),RoundNearestTiesAway),lo,hi)
    end
    # Inclusive multiply-high fallback with a 128-bit source, low word first.
    product() = (BigInt(word!(r)) + (BigInt(word!(r)) << 64)) * (width+1)
    size = big(1) << 128
    p = product()
    if mod(p,size) > size-(width+1)
        p += product() >> 128
    end
    lo + (p >> 128)
end

function magnitude!(r,lo,hi)
    center = clamp(big(0),lo,hi)
    below,above = center-lo,hi-center
    extent = max(below,above)
    a,b = cdf(-0.5),cdf(min(Float64(extent),floatmax())+0.5)
    sample = round(BigInt,inverse(a+unit!(r)*(b-a)),RoundNearestTiesAway)
    bitlength(x) = ndigits(x,base=2,pad=0)
    width = min(bitlength(extent),bitlength(sample))
    m = big(0)
    if width > 0
        base = big(1) << (width-1)
        room = min(base-1,extent-base)
        n = bitlength(room)
        while true
            m = big(0)
            for i in 0:8:n-1
                m |= BigInt((word!(r) >> 32) & 255) << i
            end
            m &= (big(1)<<n)-1
            m <= room && break
        end
        m += base
    end
    m <= below && (m > above || isone(word!(r)>>63)) ? center-m : center+m
end
