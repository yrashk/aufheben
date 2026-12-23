local h = require "hegel"

local function mirror(i, n)
    return n + 1 - i
end

local result = h.check({seed=7, cases=100}, function(tc)
    local n = tc:integer(1, 50)
    -- Lua starts at one. Draw the last position as well as the first.
    local i = tc:integer(1, n)
    local j = mirror(i, n)
    return j >= 1 and j <= n and mirror(j, n) == i
end)

print(result.status)
if result.values then print(table.concat(result.values, ", ")) end
