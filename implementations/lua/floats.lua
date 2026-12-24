-- Binary64 recording slots. Width changes the callback, never the saved value.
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

return M
