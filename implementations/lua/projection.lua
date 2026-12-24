-- Keep wide recorded choices and mapped values exact in decimal form.
local M = {}

function M.tagged(x)
    return type(x) == "table" and x[1] == "integer"
end

local function decimal(x)
    if math.type(x) == "integer" then return tostring(x) end
    assert(M.tagged(x) and #x == 2 and type(x[2]) == "string", "expected integer")
    local s = x[2]
    assert(s:match("^%-?[1-9]%d*$"), "invalid integer tag")
    local mag = s:gsub("^-", "")
    assert(#mag > 19 or (#mag == 19 and mag >= "9223372036854775808"),
        "noncanonical integer tag")
    return s
end

-- Convert magnitudes in base 10^9. Each intermediate fits a signed
-- Lua integer, including the carry from a full byte.
local base = 1000000000

function M.from_bytes(data, first, last, unsigned)
    local negative = not unsigned and data:byte(last) >= 128
    local limbs = {0}
    for i = last, first, -1 do
        local carry = data:byte(i)
        if negative then
            -- Invert the magnitude and add one at the low end.
            carry = 255 - carry + (i == first and 1 or 0)
        end
        for j = 1, #limbs do
            local n = 256 * limbs[j] + carry
            limbs[j], carry = n % base, n // base
        end
        if carry > 0 then limbs[#limbs+1] = carry end
    end
    local parts = {negative and "-" or "", tostring(limbs[#limbs])}
    for j = #limbs-1, 1, -1 do
        parts[#parts+1] = string.format("%09d", limbs[j])
    end
    local s = table.concat(parts)
    local n = tonumber(s)
    if math.type(n) == "integer" then return n end
    return {"integer",s}
end

function M.signed_bytes(x)
    local s = decimal(x)
    local negative = s:sub(1,1) == "-"
    local limbs, bytes = {}, {}
    local first = negative and 2 or 1
    for i = #s, first, -9 do
        limbs[#limbs+1] = tonumber(s:sub(math.max(i-8,first),i))
    end
    local carry = negative and 1 or 0
    repeat
        local r = 0
        for j = #limbs, 1, -1 do
            local n = base*r + limbs[j]
            limbs[j], r = n // 256, n % 256
        end
        if limbs[#limbs] == 0 then limbs[#limbs] = nil end
        if negative then
            local n = 255 - r + carry
            r, carry = n % 256, n // 256
        end
        bytes[#bytes+1] = string.char(r)
    until #limbs == 0
    if (bytes[#bytes]:byte() >= 128) ~= negative then
        bytes[#bytes+1] = string.char(negative and 255 or 0)
    end
    return table.concat(bytes)
end

local function digits(x)
    local s, out = decimal(x), {}
    local sign = s:sub(1,1) == "-" and -1 or 1
    for i = #s, sign < 0 and 2 or 1, -1 do
        out[#out+1] = sign * (s:byte(i)-48)
    end
    return out
end

function M.map(scale, x, offset)
    local a, b, sums = digits(scale), digits(x), digits(offset)
    -- Accumulate the signed products before normalizing each column.
    for i, left in ipairs(a) do
        for j, right in ipairs(b) do
            local k = i + j - 1
            sums[k] = (sums[k] or 0) + left * right
        end
    end
    -- A negative terminal carry means the result is negative. In that
    -- case normalize the negated columns to obtain its magnitude.
    local carry = 0
    for _, column in ipairs(sums) do carry = (column + carry) // 10 end
    local sign = carry < 0 and -1 or 1
    carry = 0
    for i, column in ipairs(sums) do
        local v = sign * column + carry
        sums[i] = string.char(48 + v%10)
        carry = v // 10
    end
    local s = (tostring(carry) .. string.reverse(table.concat(sums))):gsub("^0+", "")
    if s == "" then return 0 end
    if sign < 0 then s = "-" .. s end
    local n = tonumber(s)
    if math.type(n) == "integer" then return n end
    return {"integer", s}
end

function M.compare(a, b)
    if math.type(a) == "integer" and math.type(b) == "integer" then
        if a == b then return 0 end
        return a < b and -1 or 1
    end
    local x, y = decimal(a), decimal(b)
    if x == y then return 0 end
    local neg = x:sub(1,1) == "-"
    if neg ~= (y:sub(1,1) == "-") then return neg and -1 or 1 end
    local smaller = #x < #y or (#x == #y and x < y)
    return smaller ~= neg and -1 or 1
end

-- Long division only needs the residue. Shift the divisor one place
-- at a time from the leading digit and subtract at most nine times.
local function wide_multiple(x, d)
    local modulus = decimal(d)
    assert(modulus:sub(1,1) ~= "-", "invalid divisor")
    local r = decimal(x):gsub("^-", "")
    if r == "0" then return true end
    for shift = #r - #modulus, 0, -1 do
        local m = modulus .. string.rep("0", shift)
        while #r > #m or (#r == #m and r >= m) do
            local parts, borrow = {}, 0
            for i = #r, 1, -1 do
                local j = i - (#r - #m)
                local v = r:byte(i) - borrow - (j > 0 and m:byte(j) or 48)
                parts[i], borrow = string.char(48 + v%10), v < 0 and 1 or 0
            end
            r = table.concat(parts):gsub("^0+", "")
            if r == "" then return true end
        end
    end
    return false
end

function M.divisible(x, d)
    if M.tagged(d) then return wide_multiple(x, d) end
    assert(math.type(d) == "integer" and d > 0, "unsupported divisor")
    if math.type(x) == "integer" then return x%d == 0 end
    -- Compute (10*r + digit) mod d without overflowing a signed word.
    local function add(a, b)
        if a >= d-b then return a-(d-b) end
        return a+b
    end
    local r = 0
    for digit in decimal(x):gmatch("%d") do
        local twice = add(r, r)
        local four = add(twice, twice)
        r = add(add(add(four, four), twice), tonumber(digit)%d)
    end
    return r == 0
end

return M
