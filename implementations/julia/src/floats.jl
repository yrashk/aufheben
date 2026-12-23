# Float32 programs draw binary64 choices and convert only the returned value.
bits(x,narrow=false) = narrow ? UInt64(reinterpret(UInt32,Float32(x))) : reinterpret(UInt64,Float64(x))
frombits(n,narrow=false) = narrow ? Float64(reinterpret(Float32,UInt32(n))) : reinterpret(Float64,UInt64(n))
const mantissa = (UInt64(1)<<52)-1
function tagged(x)
    isfinite(x) && !isequal(x,-0.0) && return x
    u = bits(x)
    Any["float",u <= typemax(Int) ? Int(u) : Int128(u)]
end

function floatdraw!(tc,p)
    r = tc.rng
    narrow = p["width"] == 32
    e,m,largest = narrow ? (127,23,Float64(floatmax(Float32))) : (1023,52,floatmax())
    normal,tiny = 2.0^(1-e),2.0^(1-e-m)
    lo,hi = Float64(get(p,"lo",-Inf)),Float64(get(p,"hi",Inf))
    T = narrow ? Float32 : Float64
    get(p,"lo_open",false) && (lo = Float64(nextfloat(T(lo))))
    get(p,"hi_open",false) && (hi = Float64(prevfloat(T(hi))))
    nanok = get(p,"allow_nan",lo == -Inf && hi == Inf)
    infok = get(p,"allow_infinity",lo == -Inf || hi == Inf)
    snm = get(p,"snm",lo < normal && hi > -normal ? tiny : normal)
    function simplest_positive(a,b)
        ceil(a) <= b && return ceil(a)
        l,h = bits(a),bits(b)
        while (h & mantissa) != 0 && (h & (h-1)) >= l
            h &= h-1
        end
        frombits(h)
    end
    isless(hi,lo) && throw(ArgumentError("empty float interval"))
    simplest = lo > 0 ? simplest_positive(max(lo,snm),hi) :
               hi < 0 ? -simplest_positive(max(-hi,snm),-lo) : iszero(hi) ? hi : 0.0

    function valid(x)
        isnan(x) && return nanok
        !isfinite(x) && !infok && return false
        lo <= x <= hi || return false
        iszero(x) && return !isless(x,lo) && !isless(hi,x)
        abs(x) >= snm
    end
    flip() = isone(word!(r) >> 63)
    between(a,b) = between!(r,UInt64(a),UInt64(b))
    function pick(xs...)
        pool = unique([bits(x) for x in xs if valid(x)])
        isempty(pool) ? nothing : frombits(pick!(r,pool))
    end
    function signed(f)
        first = flip()
        for neg in (first,!first)
            a = max(snm,neg ? -hi : lo)
            b = min(floatmax(),neg ? -lo : hi)
            if a <= b
                v = f(a,b)
                v === nothing || return neg ? -v : v
            end
        end
        nothing
    end
    function band(start,stop)
        signed() do a,b
            l,h = bits(max(start,a)),bits(min(stop,b))
            l <= h || return nothing
            base = between(l>>52,h>>52)<<52
            frombits(between(max(base,l),min(base+mantissa,h)))
        end
    end
    function integral(half)
        signed() do a,b
            shift = half ? 0.5 : 0.0
            lower = max(half ? 0 : 1,ceil(a-shift))
            upper = min(half ? (1<<m)-1 : 1<<(m+1),floor(b-shift))
            lower <= upper || return nothing
            l,h = Int(lower),Int(upper)
            j = ndigits(l,base=2,pad=0)
            k = j-1+index!(r,ndigits(h,base=2,pad=0)-j+1)
            Float64(between(max(l,(1<<k)>>1),min(h,(1<<k)-1)))+shift
        end
    end
    function boundary(nearone)
        signed() do a,b
            l,h = bits(a,narrow),bits(min(b,largest),narrow)
            if nearone
                center = bits(1.0,narrow)
                span = UInt64(1) << (m-index!(r,m))
                sides = [(center,center+span-1),(center-2*span+1,center-1)]
                flip() && reverse!(sides)
                for (x,y) in sides
                    if max(l,x) <= min(h,y)
                        return frombits(between(max(l,x),min(h,y)),narrow)
                    end
                end
            else
                left,right = max(UInt64(1),(l+(UInt64(1)<<m)-1)>>m),h>>m
                if left <= right
                    v = between(left,right)<<m
                    return frombits(v-(flip() && v>l),narrow)
                end
            end
            nothing
        end
    end
    function fraction()
        decimal = flip()
        q = decimal ? 10^index!(r,8) : 2*Int(between(1,500))+1
        n = Int(between(1,decimal ? 100*q : 300))
        n % (decimal ? 5 : q) == 0 && (n += 1)
        x = flip() ? -n/q : n/q
        valid(x) && return x
        valid(-x) && return -x
        if isfinite(hi-lo)
            d = 2*Int(between(1,500))+1
            return lo+(hi-lo)*(Int(between(1,d-1))/d)
        end
        nothing
    end
    function successor(x)
        !narrow && isequal(x,-0.0) && return 0.0
        iszero(x) && return tiny
        frombits(bits(x,narrow)+(x < 0 ? -1 : 1),narrow)
    end

    function category(i)
        i == 0 && return pick(lo,hi,successor(lo),lo+1,hi-1,-successor(-hi))
        i == 1 && return band(normal,prevfloat(0.1))
        i == 2 && return band(tiny,normal-tiny)
        i == 3 && return boundary(true)
        i in (4,5) && return integral(i==5)
        i == 6 && return band(2.0^e,largest)
        if i in (7,8)
            k = i == 7 ? (1+e)÷2 : (1-e)÷2
            return band(2.0^(k-(i == 7 ? 1 : 2)),prevfloat(2.0^(k+1)))
        elseif i == 9 && nanok
            sign = UInt64(flip())<<63
            payload = flip() ? UInt64(1)<<51 : between(1,mantissa)
            return frombits(sign | 0x7ff0000000000000 | payload)
        end
        i == 10 && return pick(Inf,-Inf)
        i == 11 && return pick(largest,-largest)
        i == 12 && return pick(2.0^(m+1),-2.0^(m+1))
        i == 13 && return pick(0.0,-0.0)
        i == 14 && return boundary(false)
        i == 15 && return fraction()
        nothing
    end
    function samplefloat()
        if length(tc.nodes) < length(tc.prefix)
            x = tc.prefix[length(tc.nodes)+1]
            if x isa AbstractVector && first(x) == "float"
                x = frombits(last(x))
            end
            return x isa Float64 && valid(x) ? x : simplest
        end
        r === nothing && return simplest
        u,acc = unit!(r),0.0
        for (j,w) in enumerate(r.floats)
            acc += w
            if u < acc
                v = category(j-1)
                v !== nothing && valid(v) && return v
                break
            end
        end
        if flip()
            v = band(snm,floatmax())
            v !== nothing && return v
        end
        t = unit!(r)
        v = max(lo,-floatmax())*(1-t)+min(hi,floatmax())*t
        valid(v) ? v : simplest
    end
    raw = samplefloat()
    constraints = Object("min_value"=>tagged(lo),"max_value"=>tagged(hi),
        "allow_nan"=>nanok,"allow_infinity"=>infok,"smallest_nonzero_magnitude"=>snm)
    push!(tc.nodes,Object("type"=>"float","value"=>tagged(raw),"constraints"=>constraints,
                          "was_forced"=>false))
    if narrow && isfinite(raw)
        returned = Float64(Float32(raw))
        if !isfinite(returned)
            a,b = max(lo,-largest),min(hi,largest)
            returned = Float64(Float32(a+(b-a)*((bits(raw)&mantissa)/mantissa)))
        end
        return returned
    end
    raw
end
