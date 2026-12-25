-- One finite, non-forced float. The rank is computed on binary64 choices,
-- before narrowing to a callback value. Keep the sign as a separate tie-break.
local floats = require "floats"
local bits = floats.bits
local mask = (1 << 52)-1
local tag = math.mininteger

-- This permutation is its own inverse. Only reverse the fractional bits.
local function fraction(exp, mantissa)
    local n = math.min(52, 1075-exp)
    if n <= 0 then return mantissa end
    local result = mantissa & ~((1 << n)-1)
    for i = 1, n do
        result = result | ((mantissa & 1) << (n-i))
        mantissa = mantissa >> 1
    end
    return result
end

-- Use unsigned comparisons on ranks. Exact small integers precede fractions.
local function index(x)
    if x < 2^56 and math.tointeger(x) then return math.tointeger(x) end
    local word = bits(x)
    local e = word >> 52
    local rank = e >= 1023 and e-1023 or 2046-e
    return tag | (rank << 52) | fraction(e,word & mask)
end

local function decode(i)
    if i >= 0 then return (i & ((1 << 56)-1))*1.0 end
    local rank = (i >> 52) & 2047
    local e = rank <= 1023 and rank+1023 or 2046-rank
    return (string.unpack("<d",string.pack("<i8",(e << 52) | fraction(e,i & mask))))
end

local function simpler(x, y)
    local a, b = index(math.abs(x)), index(math.abs(y))
    return math.ult(a,b) or (a == b and bits(x) >= 0 and bits(y) < 0)
end

local function bisect(high, probe)
    if probe(0) then return end
    local low = 0
    while math.ult(1, high-low) do
        local mid = low + ((high-low) >> 1)
        if probe(mid) then high = mid else low = mid end
    end
end

local function nonzero(c)
    local best
    for _, negative in ipairs{false,true} do
        local lo = math.max(c.smallest_nonzero_magnitude, negative and -c.max_value or c.min_value)
        local hi = negative and -c.min_value or c.max_value
        if lo <= hi then
            local x = floats.simplest{min_value=lo,max_value=hi,smallest_nonzero_magnitude=lo}
            if negative then x = -x end
            if not best or simpler(x,best) then best = x end
        end
    end
    return best
end

return function(node, evaluate, observe)
    local best, c = node.value, node.constraints
    assert(math.abs(best) < 2^53, "large or nonfinite float shrinking unsupported")
    local seen = {[bits(best)]=true}
    local simplest = floats.simplest(c)
    local improvements = 0
    local function attempt(x, mutation)
        if improvements >= 500 then return false end
        if not floats.valid(x,c) then return false end
        if bits(x) == bits(best) then return true end
        local lower = simpler(x,best)
        if (not lower and not mutation) or seen[bits(x)] then return false end
        seen[bits(x)] = true
        local trial = evaluate({x})
        assert(#trial.nodes == 1 and trial.nodes[1].type == "float", "changed float draw shape")
        local accepted = lower and trial.verdict == "fail"
        observe(trial, "shrink", accepted)
        if accepted then
            improvements = improvements + 1
            best = x
        end
        return accepted
    end
    local function reduce()
        attempt(simplest)
        if best ~= 0 then attempt(nonzero(c)) end
        if bits(best) < 0 then attempt(-best) end
        local sign = bits(best) < 0 and -1.0 or 1.0
        local start = math.abs(best)
        if start == 0 then return end
        for p = 10, 0, -1 do
            local scale = 2^p
            local scaled = start*scale
            for _, rounded in ipairs{math.floor(scaled),math.ceil(scaled)} do
                local x = rounded/scale
                if math.ult(index(x),index(start)) then attempt(sign*x) end
            end
        end
        local rank = index(math.abs(best))
        if rank ~= 0 then
            bisect(rank, function(i) return attempt(sign*decode(i)) end)
        end
        local k, rest = math.modf(math.abs(best))
        if k > 0 then
            bisect(k, function(n)
                local prior = best
                attempt(sign*(n+rest))
                return bits(prior) ~= bits(best)
            end)
        end
    end
    local function mutations()
        -- Adjacent global ranks interleave the two signs. Probe even a
        -- higher rank, but never mark it as an accepted improvement.
        local base, sign = index(math.abs(best)), bits(best) >> 63
        for d = 1,5 do
            for _, delta in ipairs{d,-d} do
                local offset = (sign+delta)//2
                local i = base+offset
                if not (offset < 0 and math.ult(base,i)) and (i < 0 or i >> 56 == 0) then
                    local x = decode(i)
                    if (sign+delta)%2 == 1 then x = -x end
                    if not simpler(x,simplest) then attempt(x,true) end
                end
            end
        end
    end
    local before
    repeat
        repeat
            before = bits(best)
            reduce()
        until bits(best) == before
        mutations()
    until bits(best) == before
    return {best}
end
