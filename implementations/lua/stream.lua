-- Per-case xoshiro256++ stream. See NATIVE.md and LICENSE.hegel.
local function stream(seed)
    local s = {}
    for i = 1, 4 do
        local z = seed + i * 0x9e3779b97f4a7c15
        z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
        z = (z ~ (z >> 27)) * 0x94d049bb133111eb
        s[i] = z ~ (z >> 31)
    end
    return s
end

local function rotate(x, k)
    return (x << k) | (x >> (64 - k))
end

local function word(s)
    local a, b, c, d = s[1], s[2], s[3], s[4]
    local result = a + rotate(a + d, 23)
    c, d = c ~ a, d ~ b
    s[1], s[2], s[3], s[4] = a ~ d, b ~ c, c ~ (b << 17), rotate(d, 45)
    return result
end

local function unit(r)
    return (word(r) >> 11) / 2^53
end

local function gamma(r, a)
    if a < 1 then return gamma(r, a + 1) * unit(r)^(1/a) end
    local d = a - 1/3
    local c = 1/math.sqrt(9*d)
    while true do
        local x = math.sqrt(-2*math.log(1-unit(r))) * math.cos(2*math.pi*unit(r))
        local t = 1 + c*x
        if t > 0 then
            local v, u = t*t*t, unit(r)
            if u < 1-0.0331*x*x*x*x or math.log(u) < 0.5*x*x+d*(1-v+math.log(v)) then
                return d*v
            end
        end
    end
end

local function spawn(parent)
    local r = {word(parent), word(parent), word(parent), word(parent)}
    local total = 0
    r.weights = {}
    for i, a in ipairs{0.08, 0.8, 0.12, 2.2} do
        r.weights[i] = gamma(r, a)
        total = total + r.weights[i]
    end
    for i, v in ipairs(r.weights) do r.weights[i] = v / total end
    -- Float sampling parameters consume the same stream even on integer-only cases.
    r.floats, total = {}, 0
    for i = 1, 16 do
        r.floats[i] = gamma(r, i >= 10 and i <= 14 and 0.125 or 0.25)
        total = total + r.floats[i]
    end
    total = total + gamma(r, 4) -- residual mass selects the default spread
    for i, v in ipairs(r.floats) do r.floats[i] = v / total end
    return r
end

local function index(r, n)
    local x = (word(r) >> 32) * n
    local hi, lo = x >> 32, x & 0xffffffff
    if lo > 0x100000000 - n then
        hi = hi + ((lo + (((word(r) >> 32)*n) >> 32)) >> 32)
    end
    return hi + 1
end

local function pick(r, pool)
    return pool[index(r, #pool)]
end

local special, diffuse = {}, {}
for i = -8, 8 do special[#special+1] = i end
for k = 4, 13 do
    local n = 1 << k
    for _, v in ipairs{-n, 1-n, n-1, n} do special[#special+1] = v end
end
for _, n in ipairs{1 << 15, 1 << 31} do
    special[#special+1], special[#special+2] = -n, n-1
end
special[#special+1], special[#special+2] = math.mininteger, math.maxinteger
diffuse[1], diffuse[2], diffuse[3] = math.mininteger, math.mininteger+1, math.maxinteger
local function add(n)
    for i = n-1, n+1 do diffuse[#diffuse+1], diffuse[#diffuse+2] = i, -i end
end
add(510510)
add(6469693230)
add(304250263527210)
for i = 16, 62 do add(1 << i) end
local f = 1
for i = 1, 20 do f = f*i; if i >= 9 then add(f) end end
local power = 10000
for i = 5, 18 do power = power*10; add(power) end
table.sort(special)
table.sort(diffuse)

-- Narrow intervals use the union. In particular 2^31-1 and -2^31
-- must not get a second vote or increase the selection probability.
local pooled, seen = {}, {}
for _, pool in ipairs{special, diffuse} do
    for _, v in ipairs(pool) do
        if not seen[v] then
            pooled[#pooled+1] = v
            seen[v] = true
        end
    end
end
table.sort(pooled)

local function within(pool, lo, hi)
    local xs = {}
    for _, v in ipairs(pool) do
        if v > hi then break end
        if v >= lo then xs[#xs+1] = v end
    end
    return xs
end

local function outer(x)
    local z = math.log(1+math.abs(x), 2)/13
    return 0.5 + (x < 0 and -0.5 or 0.5)*z/math.sqrt(2+z*z)
end
local left, right = outer(-256), outer(256)
local density = 0.35355339059327423*(1+(math.log(257,2)/13)^2/2)^(-1.5)/(13*257*math.log(2))
local alpha = 1/(512*density+(1-(right-left)))
local beta, edge = alpha*density*512, alpha*left

local function cdf(x)
    if x < -256 then return alpha*outer(x) end
    if x <= 256 then return edge + beta*((x+256)/512) end
    return edge + beta + alpha*(outer(x)-right)
end

-- SunPro polynomial and range reduction, see LICENSE.expm1.
local function expm1(v)
    local k = math.floor(v*1.4426950408889634 + 0.5)
    local hi, lo = v-k*0.6931471803691238, k*1.9082149292705877e-10
    local x = hi-lo
    local c, h = hi-x-lo, 0.5*x*x
    local poly = 0.0
    for _, a in ipairs{-2.0109921818362437e-7,4.008217827329362e-6,-7.936507578674879e-5,
                       0.0015873015872548146,-0.03333333333333313,1.0} do
        poly = a+h*poly
    end
    local t = 3.0-poly*0.5*x
    local e = x*(h*((poly-t)/(6.0-x*t))-c)-c-h
    local scale = 2.0^k
    if k > 56 then return (x-e+1.0)*scale-1.0 end
    if k < 20 then return (x-e+(1.0-1.0/scale))*scale end
    return (x-(e+1.0/scale)+1.0)*scale
end

local function inverse(u)
    if edge < u and u < edge+beta then return -256+512*((u-edge)/beta) end
    local p = u <= edge and u/alpha or right+(u-edge-beta)/alpha
    local y = 13*((2*p-1)/math.sqrt(2*p*(1-p)))
    return (y < 0 and -1 or 1)*expm1(math.abs(y)*math.log(2))
end

-- High half of the unsigned product. Each partial sum fits in one
-- unsigned word, and Lua shifts insert zeroes even on negative words.
local function high_product(x, y)
    local mask = 0xffffffff
    local a, b = x >> 32, x & mask
    local c, d = y >> 32, y & mask
    local t = a*d + ((b*d) >> 32)
    return a*c + (t >> 32) + (((t & mask) + b*c) >> 32)
end

-- Inclusive u64 range with rand's occasional second-word correction.
local function between(r, a, b)
    local n, x = b-a+1, word(r)
    local high, low = high_product(x, n), x*n
    if math.ult(-n, low) and math.ult(low + high_product(word(r), n), low) then
        high = high+1
    end
    return a + high
end

local function scale128(r, n)
    local x = word(r)
    local y = word(r)
    local middle = y*n + high_product(x, n)
    local high = high_product(y, n)
    if math.ult(middle, y*n) then high = high+1 end
    return high, middle, x*n
end

-- rand's inclusive i128 range sampler consumes the low word first.
local function uniform(r, n)
    local high, middle, low = scale128(r, n)
    if middle == -1 and math.ult(-n, low) then
        local extra = scale128(r, n)
        if math.ult(low + extra, low) then high = high+1 end
    end
    return high
end

local function integer(r, lo, hi)
    if not r or lo == hi then return math.max(lo, math.min(hi, 0)) end
    local u = unit(r)
    if math.ult(hi-lo, 256) then
        local xs = within(pooled, lo+1, hi-1)
        xs[#xs+1], xs[#xs+2] = lo, hi
        table.sort(xs)
        if u < math.min(0.5, #xs*0.01) then return pick(r, xs) end
    else
        local cutoff = r.weights[1]
        if u < cutoff then return pick(r, {lo, hi, lo+1, hi-1}) end
        for i, pool in ipairs{special, diffuse} do
            cutoff = cutoff + r.weights[i+1]
            if u < cutoff then
                local xs = within(pool, lo, hi)
                if #xs > 0 then return pick(r, xs) end
            end
        end
    end
    local a, b = cdf(lo-0.5), cdf(hi+0.5)
    if b-a < 1e-13 then return lo + uniform(r, hi-lo+1) end
    local x = inverse(a + unit(r)*(b-a))
    -- At 2^52 even a half-unit adjustment can change an integral
    -- binary64 value. Round ties away from zero on the fraction alone.
    local whole, fraction = math.modf(x)
    if fraction >= 0.5 then whole = whole+1
    elseif fraction <= -0.5 then whole = whole-1 end
    return math.max(lo, math.min(hi, whole))
end

return {between=between, unit=unit, index=index, new=stream, spawn=spawn, integer=integer, word=word}
