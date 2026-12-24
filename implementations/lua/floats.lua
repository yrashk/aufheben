-- Binary64 recording slots. Width changes the callback, never the saved value.
local stream = require "stream"
local M = {}
local max32 = 0x1.fffffep127
local mask = (1 << 52) - 1

function M.bits(x)
    return (string.unpack("<i8", string.pack("<d", x)))
end

local function narrow(x)
    return (string.unpack("<f", string.pack("<f", x)))
end

local function up(x, small)
    if x == math.huge then return x end
    if x == 0 then return small and 2^-149 or 2^-1074 end
    local real, word = small and "<f" or "<d", small and "<i4" or "<i8"
    local bits = string.unpack(word, string.pack(real, x))
    return (string.unpack(real, string.pack(word, bits + (x < 0 and -1 or 1))))
end

local function ordered(x, y)
    if x == 0 and y == 0 then return M.bits(x) <= M.bits(y) end
    return x <= y
end

function M.domain(p)
    assert(p.width == 32 or p.width == 64, "invalid float width")
    local small = p.width == 32
    local lo, hi = (p.lo or -math.huge)*1.0, (p.hi or math.huge)*1.0
    assert(not small or (narrow(lo) == lo and narrow(hi) == hi), "inexact binary32 bound")
    if p.lo_open then lo = up(lo, small) end
    if p.hi_open then hi = -up(-hi, small) end
    assert(ordered(lo, hi), "empty float interval")
    local normal = small and 2^-126 or 2^-1022
    local tiny = small and 2^-149 or 2^-1074
    return {min_value=lo, max_value=hi,
            allow_nan=lo == -math.huge and hi == math.huge,
            allow_infinity=lo == -math.huge or hi == math.huge,
            smallest_nonzero_magnitude=lo < normal and hi > -normal and tiny or normal}
end

function M.valid(x,c)
    if x ~= x then return c.allow_nan end
    return ordered(c.min_value,x) and ordered(x,c.max_value)
        and (x == 0 or math.abs(x) >= c.smallest_nonzero_magnitude)
end

function M.project(raw, width, c)
    assert(math.type(raw) == "float", "expected a float choice")
    if raw ~= raw then
        assert(c.allow_nan, "excluded NaN")
        return raw
    end
    local lo, hi, minimum = c.min_value, c.max_value, c.smallest_nonzero_magnitude
    assert(ordered(lo, raw) and ordered(raw, hi) and
           (raw == 0 or math.abs(raw) >= minimum), "excluded float")
    if width == 64 or math.abs(raw) == math.huge then return raw end
    local x = narrow(raw)
    if math.abs(x) ~= math.huge then return x end

    -- Finite overflow redistributes the mantissa in the clipped interval.
    -- Round the product before adding the floor, then restore signed endpoints.
    local a, b = math.max(lo, -max32), math.min(hi, max32)
    local scaled = (b-a) * ((M.bits(raw) & mask) / mask)
    x = a + scaled
    if x ~= 0 and math.abs(x) < minimum then
        x = minimum > b and -minimum or minimum
    end
    if x <= a then x = a end
    if x >= b then x = b end
    return narrow(x)
end

local max64 = 0x1.fffffffffffffp1023
local function real(bits)
    return (string.unpack("<d", string.pack("<i8", bits)))
end

function M.simplest(c)
    local lo, hi = c.min_value, c.max_value
    if lo <= 0 and hi >= 0 then return hi == 0 and hi or 0.0 end
    local negative = hi < 0
    local a = math.max(c.smallest_nonzero_magnitude, negative and -hi or lo)
    local b = negative and -lo or hi
    local v = math.ceil(a) * 1.0
    if v > b then
        -- Prefer a fraction with more trailing zero bits within this interval.
        local first, last = M.bits(a), M.bits(b)
        while last & mask ~= 0 and (last & (last-1)) >= first do last = last & (last-1) end
        v = real(last)
    end
    return negative and -v or v
end

local function bit_length(n)
    local count = 0
    while n > 0 do n, count = n >> 1, count+1 end
    return count
end

function M.sample(r, width, c)
    if not r then return M.simplest(c) end
    local small = width == 32
    local e, m = small and 127 or 1023, small and 23 or 52
    local normal, tiny, largest = 2^(1-e), 2^(1-e-m), small and max32 or max64
    local lo, hi, minimum = c.min_value, c.max_value, c.smallest_nonzero_magnitude
    local function flip() return stream.word(r) < 0 end
    local function between(a,b) return stream.between(r,a,b) end
    local function valid(x)
        return M.valid(x,c)
    end
    local function pick(...)
        local choices, used = {}, {}
        for _, x in ipairs{...} do
            local bits = M.bits(x)
            if not used[bits] and valid(x) then
                used[bits] = true
                choices[#choices+1] = x
            end
        end
        if #choices > 0 then return choices[stream.index(r,#choices)] end
    end
    local function signed(draw)
        local first = flip()
        for _, negative in ipairs{first, not first} do
            local a = math.max(minimum, negative and -hi or lo)
            local b = math.min(max64, negative and -lo or hi)
            if a <= b then
                local x = draw(a,b)
                if x then return negative and -x or x end
            end
        end
    end
    local function band(start, finish)
        return signed(function(a,b)
            local l, h = M.bits(math.max(start,a)), M.bits(math.min(finish,b))
            if l > h then return end
            local base = between(l >> 52, h >> 52) << 52
            return real(between(math.max(l,base), math.min(h,base+mask)))
        end)
    end
    local function integral(half)
        local shift = half and 0.5 or 0.0
        return signed(function(a,b)
            local l = math.max(half and 0 or 1, math.ceil(a-shift))
            local h = math.min(half and (1 << m)-1 or 1 << (m+1), math.floor(b-shift))
            if l > h then return end
            local k = bit_length(l) + stream.index(r,bit_length(h)-bit_length(l)+1)-1
            return between(math.max(l,(1 << k) >> 1),math.min(h,(1 << k)-1)) + shift
        end)
    end
    local function edge(near_one)
        local function bits(x)
            if not small then return M.bits(x) end
            return (string.unpack("<I4", string.pack("<f", x)))
        end
        local function value(x)
            if not small then return real(x) end
            return (string.unpack("<f", string.pack("<I4", x)))
        end
        return signed(function(a,b)
            local l, h = bits(a), bits(math.min(b,largest))
            if near_one then
                local one, span = bits(1.0), 1 << (m-stream.index(r,m))
                local sides = {{one,one+span-1},{one-2*span+1,one-1}}
                if flip() then sides[1], sides[2] = sides[2], sides[1] end
                for _, side in ipairs(sides) do
                    local first, last = math.max(side[1],l), math.min(side[2],h)
                    if first <= last then return value(between(first,last)) end
                end
            else
                local first, last = math.max(1,(l+(1 << m)-1) >> m), h >> m
                if first <= last then
                    local v = between(first,last) << m
                    if flip() and v > l then v = v-1 end
                    return value(v)
                end
            end
        end)
    end
    local function fraction()
        local decimal = flip()
        local q = decimal and math.tointeger(10^stream.index(r,8)) or 2*between(1,500)+1
        local n = between(1, decimal and 100*q or 300)
        if n % (decimal and 5 or q) == 0 then n = n+1 end
        local x = flip() and -n/q or n/q
        if valid(x) then return x end
        if valid(-x) then return -x end
        if hi-lo < math.huge then
            local d = 2*between(1,500)+1
            return lo + (hi-lo)*(between(1,d-1)/d)
        end
    end
    local function successor(x)
        if not small and M.bits(x) == math.mininteger then return 0.0 end
        return up(x,small)
    end
    local function category(i)
        if i == 1 then return pick(lo,hi,successor(lo),lo+1,hi-1,-successor(-hi)) end
        if i == 2 then return band(normal,real(M.bits(0.1)-1)) end
        if i == 3 then return band(tiny,normal-tiny) end
        if i == 4 then return edge(true) end
        if i == 5 or i == 6 then return integral(i == 6) end
        if i == 7 then return band(2^e,largest) end
        if i == 8 or i == 9 then
            local k = i == 8 and (1+e)//2 or (1-e)//2
            return band(2^(k-(i == 8 and 1 or 2)),real(M.bits(2^(k+1))-1))
        end
        if i == 10 and c.allow_nan then
            local sign = flip() and math.mininteger or 0
            local payload = flip() and 1 << 51 or between(1,mask)
            return real(sign | 0x7ff0000000000000 | payload)
        end
        if i == 11 then return pick(math.huge,-math.huge) end
        if i == 12 then return pick(largest,-largest) end
        if i == 13 then return pick(2^(m+1),-2^(m+1)) end
        if i == 14 then return pick(0.0,-0.0) end
        if i == 15 then return edge(false) end
        if i == 16 then return fraction() end
    end
    local u, acc = stream.unit(r), 0.0
    for i, weight in ipairs(r.floats) do
        acc = acc + weight
        if u < acc then
            local x = category(i)
            if x and valid(x) then return x end
            break
        end
    end
    if flip() then
        local x = band(minimum,max64)
        if x then return x end
    end
    local t = stream.unit(r)
    local x = math.max(lo,-max64)*(1-t) + math.min(hi,max64)*t
    return valid(x) and x or M.simplest(c)
end

return M
