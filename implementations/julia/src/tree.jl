struct Retry <: Exception end
function between!(r,a::UInt64,b::UInt64)
    n = b-a+1
    product() = widemul(word!(r),n)
    hi,lo = divrem(product(),UInt128(1)<<64)
    if lo > (UInt128(1)<<64)-n
        hi += (lo+(product() >> 64)) >> 64
    end
    a+UInt64(hi)
end

# Every complete binary branch has exactly two children.
function profile(target,depth,tail)
    grow = 0.95
    depth == 0 && return (0,tail,1.0)
    level(x) = (1-grow)+grow*2*x
    lo = (1-tail)/(1-tail*2)
    hi = level(lo)
    boundary = 0
    while hi < target && boundary < min(depth,4096)
        nxt = level(hi)
        nxt-hi < 1e-9 && break
        lo,hi = hi,nxt
        boundary += 1
    end
    hi <= target && return (boundary,grow,hi)
    lo >= target && return (boundary,tail,lo)
    boundary,tail+(grow-tail)*((target-lo)/(hi-lo)),Float64(target)
end

# Forced positions ignore the recorded value. Normalize only the local
# replay buffer so strict validation still checks all ordinary choices.
function force_slot!(tc, value)
    tc.strict || return
    i = length(tc.nodes)+1
    if i == length(tc.prefix)+1
        push!(tc.prefix,value)
    else
        tc.prefix[i] = value
    end
end

function tree!(tc,p)
    maximum,depth = p["leaves"],p["depth"]
    target,attempt,reprices,leaves = 1,0,0,0
    if maximum >= 2 && span(()->flag!(tc,0.75),tc,"bool")
        span(tc,"int") do
            i = length(tc.nodes)+1
            target = if i <= length(tc.prefix)
                x = tc.prefix[i]
                x isa Int && 2 <= x <= maximum ? x : min(3,maximum)
            elseif tc.rng === nothing
                2
            else
                Int(between!(tc.rng,UInt64(2),UInt64(maximum)))
            end
            push!(tc.nodes,intnode(2,maximum,target))
        end
    end
    effective() = max(1,target >> attempt)
    function subtree(level)
        tail = 1/(2*(2+attempt)-1)
        q = if level >= depth
            0.0
        elseif effective() == 1
            tail
        else
            boundary,middle,_ = profile(effective(),depth,tail)
            level < boundary ? 0.95 : level == boundary ? middle : tail
        end
        q == 0 && force_slot!(tc, false)
        branch = span(()->flag!(tc,q,q == 0 ? false : nothing),tc,"bool")
        if !branch
            leaves >= maximum && throw(Retry())
            leaves += 1
            return integerdraw!(tc,p["lo"],p["hi"])
        end
        span(tc,"pair") do
            Any[span(()->subtree(level+1),tc,"tree") for _ in 1:2]
        end
    end
    while attempt < 9
        leaves = 0
        try
            x = subtree(0)
            forced = reprices >= 2
            retry = leaves*2 < effective() <= 2*last(profile(effective(),depth,0.0))
            if forced
                force_slot!(tc, false)
                retry = false
            elseif length(tc.nodes)<length(tc.prefix)
                retry = tc.prefix[length(tc.nodes)+1] !== false
            elseif tc.rng === nothing
                retry = false
            end
            span(()->push!(tc.nodes,boolnode(0.5,retry,forced)),tc,"bool")
            retry || return x
            reprices += 1
        catch err
            err isa Retry || rethrow()
        end
        attempt += 1
    end
    throw(Interrupted())
end
