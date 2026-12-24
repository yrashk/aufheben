-- Single bounded integer passes, following the Aufheben Python and C models.
-- Search in distances from the point in the interval nearest zero.
local abs = math.abs

local function bits(n)
    local width = 0
    while n > 0 do width, n = width+1, n >> 1 end
    return width
end

local function search(try)
    local k = 1
    while try(k) do k = k < 5 and k+1 or k*2 end
    if k <= 5 then return end
    local a, b = k//2, k
    while b-a > 1 do
        local mid = (a+b)//2
        if try(mid) then a = mid else b = mid end
    end
end

local function minimize(current, lower, prefix)
    lower(0)
    lower(1)
    local base = current()
    local width = bits(base)
    search(function(k) return k < width and lower(base % (1 << (width-k))) end)
    base = current()
    if base > 255 then
        lower(base >> (bits(base)-8))
        lower(base & 255)
    end
    while current() > 0 do
        local before = current()
        search(function(k) return lower(before >> k) end)
        for _, d in ipairs{3,5,7,10} do
            if current() >= d then lower(current()//d) end
        end
        local n = current()
        for d = 2, 1000 do
            if d*d > n then break end
            if n % d == 0 then
                if d > 7 then lower(current()//d) end
                repeat n = n//d until n % d ~= 0
            end
        end
        if n > 7 then lower(current()//n) end
        for _, radix in ipairs{10,2} do
            n = current()
            local power = radix
            while power < n and n % power == 0 do
                if (n//power) % radix ~= 0 then lower(power); break end
                power = power * radix
            end
        end
        for _, step in ipairs{2,1} do
            base = current()
            search(function(k) return k <= base//step and lower(base-k*step) end)
        end
        if current() == before then break end
    end
    base = current()
    local keep, step = 2, 1
    width = bits(base)
    while width > 8 and keep < width do
        if prefix(base >> (width-keep)) then break end
        if keep >= 8 and keep & (keep-1) == 0 then step = keep//2 end
        keep = keep + step
    end
end

local function rank(x)
    return 2*abs(x) - (x > 0 and 1 or 0)
end

-- Alternate signs within the paired part, then use the longer tail.
local function indices(lo, hi)
    local paired = math.min(-lo, hi)
    local function position(x)
        return abs(x) <= paired and rank(x) or abs(x)+paired
    end
    local function at(i)
        if i < 0 or i > hi-lo then return end
        if i <= 2*paired then
            return i%2 == 1 and (i+1)//2 or -(i//2)
        end
        return hi > -lo and i-paired or paired-i
    end
    return position, at
end

local function scalar(node, evaluate, observe)
    local c = node.constraints
    local reflected = c.max_value < 0
    local origin = reflected and c.max_value or math.max(0, c.min_value)
    local direction = reflected and -1 or 1
    local lo = reflected and 0 or c.min_value - origin
    local hi = reflected and origin - c.min_value or c.max_value - origin
    -- Keep signed rank, neighboring indices and search steps in range.
    local limit = math.maxinteger//2
    assert(lo >= -limit and hi <= limit, "integer shrink distance too large")
    local best = direction*(node.value-origin)
    local coarse = c.min_value == 0 and node.value <= 10
    local seen, adopted = {[best]=true}, 0

    local function candidate(v, mode)
        if v == best then return true end
        if v < lo or v > hi or adopted >= 500 then return false end
        local better = rank(v) < rank(best)
        if not better and not mode then return false end
        local trial
        if seen[v] == nil then
            trial = evaluate(origin + direction*v)
            seen[v] = trial.verdict == "fail"
        end
        local accept = better and mode ~= "inspect" and seen[v]
        if trial then observe(trial, "shrink", accept and not (coarse and v == 0)) end
        if accept then best, adopted = v, adopted+1 end
        return accept
    end

    local function lower(v)
        return candidate(v) or (v > 0 and candidate(-v))
    end
    local function magnitude() return abs(best) end
    local function prefix(v) return candidate(best < 0 and -v or v) end
    local function binary()
        local old
        repeat
            old = best
            minimize(magnitude, lower, prefix)
        until old == best
    end
    local function bisect()
        local old
        repeat
            old = best
            local a, b = 0, reflected and 0 or best
            while b-a > 1 do
                local mid = (a+b)//2
                if candidate(mid) then b = mid else a = mid end
            end
        until old == best
    end

    local position, at = indices(lo, hi)
    local function neighbor(x, delta)
        local v = at(position(x)+delta)
        if v then candidate(v, "probe") end
    end
    local passes = {
        function() candidate(0) end,
        function() if best < 0 then candidate(-best) end end,
        binary, bisect,
        function()
            bisect()
            if best ~= 0 then candidate(best + (best < 0 and 1 or -1), "inspect") end
        end,
        function()
            neighbor(best, 1)
            candidate(-lo >= hi and lo or hi, "probe")
        end,
        function()
            local anchor = best
            for d = 1, 5 do neighbor(anchor, d); neighbor(anchor, -d) end
        end
    }
    -- Productive passes lead the next sweep, preserving relative order.
    while true do
        local improved, idle = {}, {}
        for _, pass in ipairs(passes) do
            local previous = best
            pass()
            table.insert(previous == best and idle or improved, pass)
        end
        if #improved == 0 then return origin + direction*best end
        for _, pass in ipairs(idle) do table.insert(improved, pass) end
        passes = improved
    end
end

return {indices=indices, rank=rank, scalar=scalar, search=search, minimize=minimize}
