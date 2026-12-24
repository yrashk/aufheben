-- A mapped value may exceed the signed choice range. Keep the wire
-- decimal digits throughout multiplication, addition and comparison.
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
    -- x is one signed raw choice, so at most 19 terms meet in a column.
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
    local x, y = decimal(a), decimal(b)
    if x == y then return 0 end
    local neg = x:sub(1,1) == "-"
    if neg ~= (y:sub(1,1) == "-") then return neg and -1 or 1 end
    local smaller = #x < #y or (#x == #y and x < y)
    return smaller ~= neg and -1 or 1
end

function M.divisible(x, d)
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
